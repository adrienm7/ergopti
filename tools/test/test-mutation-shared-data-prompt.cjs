// tools/test/test-mutation-shared-data-prompt.cjs

/**
 * ==============================================================================
 * MODULE: LLM Prompt Builder Behaviors
 * DESCRIPTION:
 * The context tail, the token budget, the temperature and the context cut of an
 * LLM request at their exact limits, and the vectors every driver replays.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const builder = loadCjsModule(shared('core', 'text', 'data', 'domain', 'PromptBuilder.js'));
const { extractTail, computeMaxTokens, computeTemperature, capContext, buildParams } = builder;

// ===============================
// ===== 1) Tail =================
// ===============================

for (const empty of ['', '   \n\t', null, undefined]) {
	assert.deepEqual(extractTail(empty), { words: [], tail: '' }, String(empty));
}
assert.deepEqual(extractTail('  a \n b\t\tc  '), { words: ['a', 'b', 'c'], tail: 'a b c' });
assert.equal(extractTail('1 2 3 4 5').tail, '1 2 3 4 5');
assert.equal(extractTail('1 2 3 4 5 6').tail, '2 3 4 5 6');
assert.equal(extractTail('1 2 3 4 5 6').words.length, 6);

// ===============================
// ===== 2) Token budget =========
// ===============================

for (const uncapped of [0, undefined, null, -1]) {
	assert.equal(computeMaxTokens(uncapped), 150, String(uncapped));
}
assert.equal(computeMaxTokens(1), 16);
assert.equal(computeMaxTokens(5), 40);
assert.equal(computeMaxTokens(0.5), 15, 'never under the floor');

// ===============================
// ===== 3) Temperature ==========
// ===============================

const close = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} != ${expected}`);
close(computeTemperature(0.2, 3, true), 0.4);
close(computeTemperature(0.2, 2, true), 0.3);
close(computeTemperature(0.9, 10, true), 1);
close(computeTemperature(0.5, 3, false), 0.5);
close(computeTemperature(1.5, 1, true), 1.5);
assert.equal(computeTemperature(0.15, 1, false), 0);
close(computeTemperature(0.16, 1, false), 0.16);
close(computeTemperature(0.05, 2, false), 0.05);
close(computeTemperature(0.05, 2, true), 0.15);

// ===============================
// ===== 4) Context cut ==========
// ===============================

const text = Array.from({ length: 500 }, (_, index) => String.fromCharCode(33 + (index % 90))).join(
	''
);
assert.equal(capContext(text, 0), text);
assert.equal(capContext(text, -3), text);
assert.equal(capContext(text, undefined), text);
assert.equal(capContext(text, 1), text.slice(-100), 'never under 100 characters');
assert.equal(capContext(text, 2), text.slice(-100));
assert.equal(capContext(text, 5), text.slice(-200));
assert.equal(capContext('short', 1), 'short');
assert.equal(capContext(text.slice(0, 101), 1), text.slice(1, 101));

// ===============================
// ===== 5) Whole request ========
// ===============================

assert.deepEqual(buildParams('one two'), {
	context: 'one two',
	context_tail: 'one two',
	max_tokens: 150,
	temperature: 0,
	min_words: 1,
	max_words: 0,
	language: 'fr',
	num_predictions: 1
});
assert.deepEqual(
	buildParams(text, {
		max_words: 3,
		min_words: 2,
		num_predictions: 3,
		temperature: 0.5,
		language: 'de'
	}),
	{
		context: text.slice(-120),
		context_tail: text,
		max_tokens: 28,
		temperature: 0.5,
		min_words: 2,
		max_words: 3,
		language: 'de',
		num_predictions: 3
	}
);
assert.equal(buildParams('x', { temperature: 0, num_predictions: 2 }).temperature, 0);
close(buildParams('x', { num_predictions: 2 }).temperature, 0.1);
close(buildParams('x', { num_predictions: 2, auto_raise_temp: true }).temperature, 0.2);

// ===============================
// ===== 6) Driver vectors =======
// ===============================

const corpus = JSON.parse(
	fs.readFileSync(shared('tests', 'corpus', 'prompt_builder', 'vectors.json'), 'utf8')
);
for (const [name, value] of Object.entries(corpus.constants)) {
	assert.strictEqual(builder[name], value, name);
}
const vectors = builder.promptBuilderTestVectors();
// The corpus adds cases of its own after the module's.
assert.deepEqual(
	vectors.map((vector) => vector.id),
	corpus.vectors.slice(0, vectors.length).map((vector) => vector.id)
);
for (const [index, vector] of vectors.entries()) {
	const pinned = corpus.vectors[index];
	assert.ok(vector.description, vector.id);
	assert.equal(vector.buffer, pinned.buffer, vector.id);
	// The module states the fields a case is about; the corpus states them all.
	for (const part of ['config', 'expected']) {
		for (const [key, value] of Object.entries(vector[part])) {
			assert.strictEqual(value, pinned[part][key], `${vector.id} ${part}.${key}`);
		}
		assert.ok(Object.keys(vector[part]).length > 0, `${vector.id} ${part}`);
	}
	const built = buildParams(vector.buffer, vector.config);
	for (const [key, value] of Object.entries(vector.expected)) {
		if (key === 'context_length_max') assert.equal(built.context.length, value, vector.id);
		else if (key === 'temperature') close(built[key], value);
		else assert.strictEqual(built[key], value, `${vector.id} ${key}`);
	}
}

console.log('PASS LLM prompt builder behaviors');
