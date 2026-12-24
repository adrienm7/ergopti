// tools/test/test-mutation-a11y-prefs-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Accessibility Preferences Behaviour
 * DESCRIPTION:
 * Exact behaviour of _shared/ui/a11y_prefs.js: the closed lists, the seed and
 * storage precedence, the root attributes, the font links, the host push and
 * the reduced-motion answer, run in a VM with a recording document.
 *
 * FEATURES & RATIONALE:
 * 1. Each load is a fresh page, so load-time behaviour is checked too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'a11y_prefs.js');
const CODE = fs.readFileSync(SOURCE, 'utf8');
const KEY = 'ergopti-a11y-preferences';
const SRC = 'https://host.test/base/ui/a11y_prefs.js';
const EXPECTED = {
	motion: { attribute: 'data-a11y-motion', values: ['system', 'reduce'] },
	font: { attribute: 'data-a11y-font', values: ['default', 'hyperlegible', 'dyslexic'] },
	text: { attribute: 'data-a11y-text', values: ['100', '125', '150', '200'] },
	spacing: { attribute: 'data-a11y-spacing', values: ['default', 'wide'] },
	measure: { attribute: 'data-a11y-measure', values: ['default', 'short'] },
	align: { attribute: 'data-a11y-align', values: ['default', 'start'] },
	contrast: { attribute: 'data-a11y-contrast', values: ['default', 'high'] },
	colors: { attribute: 'data-a11y-colors', values: ['default', 'cvd'] }
};

const tests = [];
const test = (name, fn) => tests.push([name, fn]);
const plain = (value) => JSON.parse(JSON.stringify(value));

/** A document recording attributes and head children. */
function fakeDocument(src) {
	const attributes = {};
	const head = [];
	const doc = {
		currentScript: src ? { src } : null,
		attributes,
		headChildren: head,
		head: { appendChild: (child) => head.push(child) },
		getElementById: (id) => head.find((child) => child.id === id) || null,
		createElement: (tag) => ({ tag })
	};
	doc.documentElement = {
		ownerDocument: doc,
		setAttribute: (name, value) => (attributes[name] = value),
		getAttribute: (name) => (name in attributes ? attributes[name] : null),
		removeAttribute: (name) => delete attributes[name]
	};
	return doc;
}

/** Loads the script in a page. */
function load({ src = SRC, stored = null, storage, seed, matchMedia } = {}) {
	const document = fakeDocument(src);
	const items = new Map(stored === null ? [] : [[KEY, stored]]);
	const listeners = {};
	const window = {
		localStorage: storage || {
			getItem: (key) => (items.has(key) ? items.get(key) : null),
			setItem: (key, value) => items.set(key, value),
			removeItem: (key) => items.delete(key)
		},
		addEventListener: (type, listener) => (listeners[type] = listener),
		matchMedia
	};
	if (seed !== undefined) window.__ergopti_reading = seed;
	const context = vm.createContext(withMutant({ window, document, URL }));
	vm.runInContext(CODE, context, { filename: SOURCE });
	return { api: window.ErgoptiA11yPrefs, window, document, items, listeners };
}

const read = (options) => plain(load(options).api.read());

test('the key and the closed lists are exact', () => {
	const { api } = load();
	assert.equal(api.STORAGE_KEY, KEY);
	assert.deepEqual(plain(api.PREFERENCES), EXPECTED);
});

test('every non-default value is applied, every default or unknown one is not', () => {
	const { api, document } = load({ src: null });
	for (const [name, { attribute, values }] of Object.entries(EXPECTED)) {
		for (const value of values.slice(1)) {
			assert.deepEqual(plain(api.apply({ [name]: value })), { [name]: value });
			assert.deepEqual(document.attributes, { [attribute]: value });
		}
		for (const value of [values[0], 'nope', 125, undefined]) {
			api.apply({ [name]: values[1] });
			assert.deepEqual(plain(api.apply({ [name]: value })), {});
			assert.deepEqual(document.attributes, {});
		}
	}
	for (const raw of [null, undefined, 'motion', 3, Object.assign(() => {}, { motion: 'reduce' })])
		assert.deepEqual(plain(api.apply(raw)), {});
});

test('the stored preferences apply at load', () => {
	const { document, api } = load({ stored: '{"motion":"reduce","text":"125","x":"y"}' });
	assert.deepEqual(document.attributes, {
		'data-a11y-motion': 'reduce',
		'data-a11y-text': '125'
	});
	assert.deepEqual(plain(api.read()), { motion: 'reduce', text: '125' });
});

test('absent, blocked or malformed storage reads as no preference', () => {
	assert.deepEqual(read(), {});
	assert.deepEqual(read({ stored: '' }), {});
	assert.deepEqual(read({ stored: '{oops' }), {});
	assert.deepEqual(read({ stored: 'null' }), {});
	const blocked = {
		getItem() {
			throw new Error('blocked');
		}
	};
	assert.deepEqual(read({ storage: blocked }), {});
});

test("the host's seed wins over storage and is sanitized", () => {
	const stored = '{"motion":"reduce"}';
	assert.deepEqual(read({ stored, seed: { text: '150', font: 'comic' } }), { text: '150' });
	assert.deepEqual(read({ stored, seed: {} }), {});
	for (const seed of [null, 'x', Object.assign(() => {}, { text: '150' })])
		assert.deepEqual(read({ stored, seed }), { motion: 'reduce' });
});

test('a picked font is linked once, beside the script', () => {
	const { api, document } = load();
	assert.deepEqual(document.headChildren, []);
	for (const [font, folder] of [
		['hyperlegible', 'atkinson-hyperlegible'],
		['dyslexic', 'opendyslexic']
	]) {
		document.headChildren.length = 0;
		api.apply({ font });
		api.apply({ font });
		assert.deepEqual(plain(document.headChildren), [
			{
				tag: 'link',
				id: `ergopti-a11y-font-${font}`,
				rel: 'stylesheet',
				href: `https://host.test/base/ui/fonts/${folder}/font.css`
			}
		]);
	}
	api.apply({ text: '125' });
	assert.equal(document.headChildren.length, 1);
});

test('an inline page links no font', () => {
	const { api, document } = load({ src: null });
	api.apply({ font: 'dyslexic' });
	assert.equal(document.attributes['data-a11y-font'], 'dyslexic');
	assert.deepEqual(document.headChildren, []);
});

test('another root is styled with its own document', () => {
	const { api, document } = load();
	const other = fakeDocument(null);
	api.apply({ font: 'dyslexic' }, other.documentElement);
	assert.deepEqual(other.attributes, { 'data-a11y-font': 'dyslexic' });
	assert.equal(other.headChildren.length, 1);
	assert.deepEqual(document.attributes, {});
	assert.deepEqual(document.headChildren, []);
});

test('save applies, stores the clean map and removes an empty one', () => {
	const { api, document, items } = load();
	assert.equal(api.save({ align: 'start', junk: 1 }), true);
	assert.equal(items.get(KEY), '{"align":"start"}');
	assert.deepEqual(document.attributes, { 'data-a11y-align': 'start' });
	assert.equal(api.save({ align: 'default' }), true);
	assert.equal(items.has(KEY), false);
	assert.deepEqual(document.attributes, {});
});

test('a refused write still applies', () => {
	const refuse = () => {
		throw new Error('quota');
	};
	const { api, document } = load({
		storage: { getItem: () => null, setItem: refuse, removeItem: refuse }
	});
	assert.equal(api.save({ colors: 'cvd' }), false);
	assert.deepEqual(document.attributes, { 'data-a11y-colors': 'cvd' });
	assert.equal(api.save({}), false);
});

test("a host's push replaces the seed and the font stylesheet", () => {
	const { api, window, document } = load({ src: null, stored: '{"motion":"reduce"}' });
	assert.deepEqual(plain(api.receiveHost({ contrast: 'high', x: 1 })), { contrast: 'high' });
	assert.deepEqual(plain(window.__ergopti_reading), { contrast: 'high' });
	assert.deepEqual(document.attributes, { 'data-a11y-contrast': 'high' });
	assert.deepEqual(document.headChildren, []);
	api.receiveHost({}, null);
	assert.deepEqual(document.headChildren, []);
	api.receiveHost({ font: 'dyslexic' }, '@font-face{}');
	assert.deepEqual(plain(document.headChildren), [
		{ tag: 'style', id: 'ergopti-a11y-host-font', textContent: '@font-face{}' }
	]);
	api.receiveHost({}, '');
	assert.deepEqual(plain(document.headChildren), [
		{ tag: 'style', id: 'ergopti-a11y-host-font', textContent: '' }
	]);
});

test('motion is reduced by the preference or by the system', () => {
	const system = (matches) => (query) => ({
		matches: matches && query === '(prefers-reduced-motion: reduce)'
	});
	assert.equal(load().api.reducedMotion(), false);
	assert.equal(load({ matchMedia: system(false) }).api.reducedMotion(), false);
	assert.equal(load({ matchMedia: system(true) }).api.reducedMotion(), true);
	assert.equal(load({ stored: '{"motion":"reduce"}' }).api.reducedMotion(), true);
});

test('a storage change of this key, or a clear, applies again', () => {
	const { document, items, listeners } = load();
	items.set(KEY, '{"spacing":"wide"}');
	listeners.storage({ key: 'other' });
	assert.deepEqual(document.attributes, {});
	listeners.storage({ key: KEY });
	assert.deepEqual(document.attributes, { 'data-a11y-spacing': 'wide' });
	items.set(KEY, '{"measure":"short"}');
	listeners.storage({ key: null });
	assert.deepEqual(document.attributes, { 'data-a11y-measure': 'short' });
});

let failed = 0;
for (const [name, fn] of tests) {
	try {
		fn();
		console.log(`ok - ${name}`);
	} catch (error) {
		failed += 1;
		console.error(`not ok - ${name}\n${error.stack}`);
	}
}
if (failed) {
	console.error(`FAIL test-mutation-a11y-prefs-behaviour (${failed} of ${tests.length})`);
	process.exit(1);
}
console.log(`PASS test-mutation-a11y-prefs-behaviour (${tests.length} tests)`);
