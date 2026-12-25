// tools/test/ui-pages/scripts/theme-choice.test.cjs

/**
 * ==============================================================================
 * MODULE: Chosen Theme Behaviour Test
 * DESCRIPTION:
 * Runs the real theme_choice.js: the linked theme and the framing page's messages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const source = fs.readFileSync(shared('ui/theme_choice.js'), 'utf8');
const ORIGIN = 'https://site.test';

/**
 * Loads the script in a fresh framed page.
 * @param {string} search The page's query string.
 * @param {string} [theme] A data-theme already on the root.
 */
function load(search, theme) {
	const dataset = theme === undefined ? {} : { theme };
	const listeners = [];
	const warnings = [];
	const parent = {};
	const window = {
		parent,
		addEventListener: (type, fn) => listeners.push({ type, fn })
	};
	vm.runInContext(
		source,
		vm.createContext(
			withMutant({
				window,
				document: { documentElement: { dataset } },
				location: { search, origin: ORIGIN },
				console: { warn: (...args) => warnings.push(args) },
				URLSearchParams
			})
		)
	);
	assert.deepEqual(
		listeners.map((entry) => entry.type),
		['message']
	);
	const send = (data, origin = ORIGIN, from = parent) =>
		listeners[0].fn({ data, origin, source: from });
	return { dataset, warnings, send };
}

// The link
for (const [search, expected] of [
	['?theme=dark', { theme: 'dark' }],
	['?theme=light', { theme: 'light' }],
	['?lang=fr&theme=dark', { theme: 'dark' }]
]) {
	const page = load(search);
	assert.deepEqual(page.dataset, expected, search);
	assert.deepEqual(page.warnings, [], search);
}
for (const search of ['', '?lang=fr', '?Theme=dark']) {
	const page = load(search, 'light');
	assert.deepEqual(page.dataset, { theme: 'light' }, search);
	assert.deepEqual(page.warnings, [], `no link, no warning: ${search}`);
}
const system = load('?theme=system', 'dark');
assert.deepEqual(system.dataset, {});
assert.equal('theme' in system.dataset, false);
assert.deepEqual(system.warnings, []);
for (const [search, value] of [
	['?theme=sepia', 'sepia'],
	['?theme=', '']
]) {
	const page = load(search, 'dark');
	assert.deepEqual(page.dataset, { theme: 'dark' }, search);
	assert.deepEqual(page.warnings, [[`theme choice: unknown theme ${value}`]]);
}

// The messages
const page = load('');
page.send({ type: 'ergopti-theme', theme: 'dark' });
assert.deepEqual(page.dataset, { theme: 'dark' });
page.send({ type: 'ergopti-theme', theme: 'light' });
assert.deepEqual(page.dataset, { theme: 'light' });
page.send({ type: 'ergopti-theme', theme: 'system' });
assert.deepEqual(page.dataset, {});
assert.deepEqual(page.warnings, []);
page.send({ type: 'ergopti-theme', theme: 'blue' });
assert.deepEqual(page.dataset, {});
assert.deepEqual(page.warnings, [['theme choice: unknown theme blue']]);

const deaf = load('', 'light');
const dark = { type: 'ergopti-theme', theme: 'dark' };
deaf.send(dark, 'https://evil.test');
deaf.send(dark, ORIGIN, {});
deaf.send(dark, 'https://evil.test', {});
for (const data of [null, undefined, '', 0, {}, { type: 'other', theme: 'dark' }]) deaf.send(data);
assert.deepEqual(deaf.dataset, { theme: 'light' });
assert.deepEqual(deaf.warnings, []);

console.log('[OK] theme_choice: linked theme, parent messages and refusals.');
