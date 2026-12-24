// tools/test/mutation/tools/bench-ai/ai-app-request.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Request Builder Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/lib/app-request.cjs on written configurations: the
 * variant temperatures at each threshold, the prompt, the context cap, the
 * stops and the refusals.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import App from '../../../../bench/ai-keystroke/lib/app-request.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { loadAppConfig, buildRequest, variantTemperature, ROOT } = App;

test('the root is the repository and the configuration is the shared data', () => {
	assert.equal(ROOT, repoPaths.REPO_ROOT);
	const config = loadAppConfig();
	assert.deepEqual(Object.keys(config), ['defaults', 'inference', 'profiles', 'live']);
	for (const [key, name] of [
		['defaults', 'defaults'],
		['inference', 'inference'],
		['profiles', 'profiles'],
		['live', 'live']
	])
		assert.deepEqual(
			config[key],
			JSON.parse(fs.readFileSync(path.join(repoPaths.abs('ai', 'data'), `${name}.json`), 'utf8'))
		);
});

const policy = {
	step_default: 0.1,
	step_when_base_le_0_15: 0.3,
	step_when_base_le_0_35: 0.2,
	effective_base_floor: 0.25,
	max_temperature: 1.2
};
const close = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} != ${expected}`);

test('the step depends on the base temperature, both thresholds included', () => {
	close(variantTemperature(policy, 0.15, 2), 0.55);
	close(variantTemperature(policy, 0.16, 2), 0.45);
	close(variantTemperature(policy, 0.35, 2), 0.55);
	close(variantTemperature(policy, 0.36, 2), 0.46);
	close(variantTemperature(policy, 0.5, 3), 0.7);
});

test('the first variant keeps the base, later ones start from the floor, capped', () => {
	close(variantTemperature(policy, 0.1, 1), 0.1);
	close(variantTemperature(policy, 0.1, 2), 0.55);
	close(variantTemperature(policy, 0.25, 3), 0.65);
	close(variantTemperature(policy, 0.9, 9), 1.2);
});

/** A small configuration whose every figure can be told apart. */
function config(overrides = {}) {
	return {
		defaults: {
			llm_min_words: 2,
			llm_temperature: 0.1,
			llm_auto_raise_temp: true,
			llm_context_length: 10,
			...overrides
		},
		inference: { diversity_temperature: policy, stop_sequences: { line: ['\n'] } },
		profiles: [
			{
				id: 'p',
				system_single:
					'Say {min_words}-{max_words} ({min_words}/{max_words}) in {language}, {language}. {context}'
			},
			{ id: 'raw', system_single: ' {context} ' },
			{ id: 'b', batch: true, system_single: '{context}' },
			{ id: 'n', system_single: 'no slot' }
		]
	};
}
const options = { profile: 'p', maxWords: 5, variants: 3, language: 'fr' };

test('the request carries the template as system turn and the text last', () => {
	const built = buildRequest(config(), 'abcdefgh', options);
	assert.deepEqual(built.messages, [
		{ role: 'system', content: 'Say 2-5 (2/5) in fr, fr. ' },
		{ role: 'user', content: built.context }
	]);
	assert.equal(built.context, 'abcdefgh');
	assert.equal(built.prompt, 'abcdefgh');
	assert.equal(built.maxTokens, 40);
	assert.deepEqual(built.stop, ['\n']);
	assert.equal(built.temperatures.length, 3);
	close(built.temperatures[0], 0.1);
	close(built.temperatures[1], 0.55);
	close(built.temperatures[2], 0.85);
	assert.equal(typeof built.temperature, 'number');
});

test('the minimum words never exceed the maximum', () => {
	const built = buildRequest(config(), 'abc', { ...options, maxWords: 1 });
	assert.match(built.messages[0].content, /^Say 1-1 /);
});

test('an empty system turn is left out, and no auto-raise keeps one temperature', () => {
	const built = buildRequest(config({ llm_auto_raise_temp: false }), 'abc', {
		...options,
		profile: 'raw'
	});
	assert.deepEqual(built.messages, [{ role: 'user', content: 'abc' }]);
	assert.deepEqual(built.temperatures, [0.1, 0.1, 0.1]);
});

test('a positive context length keeps that many characters', () => {
	assert.equal(buildRequest(config(), 'abcdefghij', options).context, 'abcdefghij');
	assert.equal(buildRequest(config(), 'abcdefghijKL', options).context, 'cdefghijKL');
	const uncapped = 'word '.repeat(3);
	for (const cap of [0, -1]) {
		const built = buildRequest(config({ llm_context_length: cap }), uncapped, options);
		assert.equal(built.context, uncapped, `cap ${cap}`);
	}
});

test('a completion keeps the last 240 code points and its own stops', () => {
	const text = `ab${'😀'.repeat(240)}`;
	const built = buildRequest(config({ llm_context_length: 0 }), text, {
		...options,
		api: 'completions'
	});
	assert.equal(Array.from(built.prompt).length, Math.min(240, Array.from(built.context).length));
	assert.equal(built.prompt, Array.from(built.context).slice(-240).join(''));
	const long = buildRequest(config({ llm_context_length: 1000 }), `x${'a '.repeat(450)}`, {
		...options,
		api: 'completions'
	});
	assert.equal(long.prompt, Array.from(long.context).slice(-240).join(''));
	assert.deepEqual(built.stop, ['\n\n', '</', '"', '- ']);
});

test('an unknown, batch or slotless profile is refused', () => {
	assert.throws(() => buildRequest(config(), 'a', { ...options, profile: 'z' }), {
		message: 'Unknown prompt profile: z'
	});
	assert.throws(() => buildRequest(config(), 'a', { ...options, profile: 'b' }), {
		message: 'Batch profiles are measured by the "n" strategy instead'
	});
	assert.throws(() => buildRequest(config(), 'a', { ...options, profile: 'n' }), {
		message: 'Profile n is not a {context} profile; only basic and raw are replayed'
	});
});

test('only a buffer longer than a positive cap replaces the builder context', () => {
	// The shared builder keeps a short tail for one word, which the cap overrides.
	const long = 'word '.repeat(400);
	const kept = buildRequest(config({ llm_context_length: 0 }), long, {
		...options,
		maxWords: 1
	}).context;
	assert.ok(kept.length < 500, 'the builder cuts the buffer');
	for (const [cap, context] of [
		[long.length, kept],
		[long.length + 1, kept],
		[long.length - 1, long.slice(1)],
		[400, long.slice(-400)]
	]) {
		const built = buildRequest(config({ llm_context_length: cap }), long, {
			...options,
			maxWords: 1
		});
		assert.equal(built.context, context, `cap ${cap}`);
		assert.equal(built.prompt, context.slice(-240), `prompt at cap ${cap}`);
	}
});
