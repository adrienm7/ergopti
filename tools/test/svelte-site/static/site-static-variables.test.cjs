// tools/test/svelte-site/static/site-static-variables.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Template Try-out Test
 * DESCRIPTION:
 * Behaviour of the page script variables.js with stand-in engine files and clock.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

const NOW = 1_700_000_000_999;

/** A clock stopped at a local time. */
class Clock {
	getFullYear = () => 2031;
	getMonth = () => 0;
	getDate = () => 2;
	getHours = () => 3;
	getMinutes = () => 4;
	getSeconds = () => 5;
	getTime = () => NOW;
}

/** A page with the try-out run on it. */
function page({ idle = true, randomUUID = () => 'new-uuid', missing } = {}) {
	const field = new Element('textarea', { value: 'good' });
	const output = new Element('output', { text: '' });
	const tryOut = new Element('div', {
		dataset: {
			owner: '/engine',
			failed: 'No engine',
			refusals: '{"bad":"Refused: bad"}',
			names: '{"days":["lundi"]}',
			scripts: '["registry.js","template.js"]'
		}
	})
		.on('textarea', field)
		.on('output', output);
	const scripts = [];
	const head = new Element('head');
	head.append = (script) => {
		scripts.push(script);
		setImmediate(() => (script.src.endsWith(missing) ? script.onerror() : script.onload()));
	};
	const document = new Element('document', {
		head,
		createElement: (tag) => new Element(tag)
	}).on('.template', tryOut);
	const registries = [];
	const calls = [];
	const engine = {};
	const HOTSTRING_TEMPLATE = { create: (registry) => ({ engine, registry }) };
	const HOTSTRING_TEMPLATE_PICKER = {
		create: (registry, made) => {
			assert.equal(made.engine, engine);
			assert.equal(made.registry, registry);
			registries.push(registry);
			return {
				validate: (text, system) => {
					calls.push(['validate', text, system]);
					return text.startsWith('invalid') ? { ok: false, code: 'bad' } : { ok: true };
				},
				previewOf: (text, system) => {
					calls.push(['preview', text, system]);
					return text === 'good' ? { ok: true, text: 'typed good' } : { ok: false, code: 'bad' };
				},
				describeRefusal: (refusal, words) => `${refusal.code}: ${words(refusal.code)}`
			};
		}
	};
	const scheduled = [];
	const sizes = [];
	const globals = {
		document,
		Date: Clock,
		HOTSTRING_TEMPLATE_REGISTRY: { version: 3, preview: { uuid: 'sample', clipboard: 'clip' } },
		HOTSTRING_TEMPLATE,
		HOTSTRING_TEMPLATE_PICKER,
		crypto: {
			randomUUID,
			getRandomValues: (array) => {
				sizes.push(array.length);
				array[0] = 42;
				return array;
			}
		}
	};
	if (idle) globals.requestIdleCallback = (task) => scheduled.push(task);
	const made = run('variables.js', globals);
	return {
		field,
		output,
		scripts,
		registries,
		calls,
		scheduled,
		sizes,
		window: made.window,
		errors: made.errors
	};
}

check(async () => {
	const made = page();
	assert.equal(made.scripts.length, 0, 'the engine waits for an idle page');
	assert.equal(made.scheduled.length, 1);
	assert.equal(made.window.listeners.length, 0);
	made.scheduled[0]();
	await settle();
	assert.deepEqual(
		made.scripts.map((script) => [script.tagName, script.src, script.async]),
		[
			['SCRIPT', '/engine/registry.js', false],
			['SCRIPT', '/engine/template.js', false]
		]
	);
	assert.equal(made.output.textContent, 'typed good');
	assert.deepEqual(plain(made.registries[0]), {
		version: 3,
		preview: {
			uuid: 'new-uuid',
			clipboard: 'clip',
			now: { year: 2031, month: 1, day: 2, hour: 3, min: 4, sec: 5 },
			timestamp: 1_700_000_000,
			random_offset: 42
		},
		english_names: { days: ['lundi'] }
	});
	assert.deepEqual(made.sizes, [1]);
	assert.deepEqual(made.calls, [
		['validate', 'good', 'windows'],
		['preview', 'good', 'windows']
	]);

	// The field is followed: an invalid template and a refused preview say why.
	made.field.value = 'invalid';
	await made.field.emit('input');
	assert.equal(made.output.textContent, 'bad: Refused: bad');
	assert.equal(made.calls.length, 3, 'an invalid template is not previewed');
	made.field.value = 'other';
	await made.field.emit('input');
	assert.equal(made.output.textContent, 'bad: Refused: bad');
	assert.equal(made.calls.length, 5);

	// A browser without random identifiers keeps the sample one.
	const older = page({ idle: false, randomUUID: null });
	assert.equal(older.scripts.length, 0);
	await older.window.emit('load');
	await settle();
	assert.equal(older.registries[0].preview.uuid, 'sample');

	const broken = page({ missing: 'template.js' });
	broken.scheduled[0]();
	await settle();
	assert.equal(broken.output.textContent, 'No engine');
	assert.equal(broken.errors[0][0], '[variables] The engine did not start:');
	assert.equal(broken.errors[0][1].message, '/engine/template.js did not load');
	assert.equal(broken.field.listeners.length, 0);
});
