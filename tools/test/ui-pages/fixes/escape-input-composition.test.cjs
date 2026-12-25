// tools/test/ui-pages/fixes/escape-input-composition.test.cjs

/**
 * ==============================================================================
 * MODULE: Escape During an Input Method Composition
 * DESCRIPTION:
 * Escape that dismisses an input method composition closes no window and leaves
 * no editor; a plain Escape still does (escape-input-composition).
 *
 * FEATURES & RATIONALE:
 * 1. Each page runs over a document that answers anything, so only its key
 *    listeners and what they post to the host are observed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

/** A value that answers any property read or call with another like it. */
function anything(overrides = {}) {
	// No children and no parent: a page that empties or walks a tree must end.
	const ends = { firstChild: null, lastChild: null, parentNode: null, parentElement: null };
	const made = new Map(Object.entries({ ...ends, nextSibling: null, ...overrides }));
	return new Proxy(function () {}, {
		get(_target, name) {
			if (name === Symbol.toPrimitive) return () => '';
			if (name === Symbol.iterator) return function* () {};
			if (name === 'then') return undefined;
			if (name === 'length') return 0;
			if (!made.has(name)) made.set(name, anything());
			return made.get(name);
		},
		set(_target, name, value) {
			made.set(name, value);
			return true;
		},
		apply: () => anything()
	});
}

/** The scripts of a page, in the order its document loads them; the host bridge is this test's. */
function scriptsOf(folder) {
	const html = fs.readFileSync(shared(`ui/${folder}/index.html`), 'utf8');
	return [...html.matchAll(/<script src="([^"]+)"/g)]
		.map(([, source]) => source)
		.filter((source) => !source.endsWith('host_bridge.js'))
		.map((source) => shared(path.posix.join('ui', folder, source)));
}

/** Loads one page's scripts and returns what a key press makes it post. */
function page(folder) {
	const posted = [];
	const timers = [];
	const listeners = {};
	const listen = (type, listener) => (listeners[type] ??= []).push(listener);
	const element = () => anything({ hidden: true, value: '', textContent: '' });
	const document = anything({
		addEventListener: listen,
		getElementById: element,
		querySelector: element,
		querySelectorAll: () => [],
		createElement: element,
		readyState: 'loading'
	});
	const sandbox = withMutant({
		document,
		addEventListener: () => {},
		makeHostBridge: () => (message) => posted.push(message),
		console,
		setTimeout: (run) => timers.push(run),
		clearTimeout: () => {},
		fetch: () => new Promise(() => {}),
		ErgoptiHost: anything()
	});
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	for (const file of scriptsOf(folder))
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
	for (const loaded of listeners.DOMContentLoaded ?? []) loaded();
	timers.length = 0;
	posted.length = 0;
	return (init) => {
		const event = { key: 'Escape', target: anything(), preventDefault() {}, ...init };
		for (const listener of listeners.keydown) listener(event);
		// A page may post from a timer, to let the key event finish first.
		for (const run of timers.splice(0)) run();
		return posted.splice(0).length;
	};
}

for (const folder of [
	'keep_awake_library',
	'shortcut_sequences_editor',
	'layout_manager',
	'update_check',
	'action_picker'
]) {
	test(`${folder} leaves a composing Escape to the input method`, () => {
		const press = page(folder);
		assert.equal(press({ isComposing: true }), 0);
		assert.equal(press({ keyCode: 229 }), 0);
		assert.equal(press({}), 1, 'a plain Escape still reaches the host');
	});
}
