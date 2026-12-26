// tools/test/ui-pages/scripts/page-locale.test.cjs

/**
 * ==============================================================================
 * MODULE: Page Locale Behaviour Test
 * DESCRIPTION:
 * Runs the real page_locale.js in a vm page: root language, direction and load.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const source = fs.readFileSync(shared('ui/page_locale.js'), 'utf8');

/**
 * Loads the script in a fresh page.
 * @param {object} [seed] Extra window properties set before the script runs.
 * @returns {{window: object, root: object}}
 */
function load(seed = {}) {
	const window = { ...seed };
	const root = {};
	vm.runInContext(
		source,
		vm.createContext(withMutant({ window, document: { documentElement: root } }))
	);
	return { window, root };
}

for (const [code, dir] of [
	['ar', 'rtl'],
	['he', 'rtl'],
	['AR', 'rtl'],
	['he-IL', 'rtl'],
	['ar-EG', 'rtl'],
	['fr', 'ltr'],
	['en', 'ltr'],
	['pt-BR', 'ltr'],
	['a', 'ltr'],
	['arn', 'ltr'],
	['fr-AR', 'ltr']
]) {
	const { window, root } = load();
	window.setPageLocale(code);
	assert.deepEqual(root, { lang: code, dir }, code);
}

for (const bad of ['', undefined, null, 42, ['fr']]) {
	const { window, root } = load();
	assert.throws(() => window.setPageLocale(bad), {
		name: 'TypeError',
		message: 'page_locale: a locale code is required'
	});
	assert.deepEqual(root, {}, 'a refused code touches nothing');
}

// The host's seeded locale is applied as the script runs
assert.deepEqual(load({ _i18n_locale: 'he' }).root, { lang: 'he', dir: 'rtl' });
assert.deepEqual(load({ _i18n_locale: 'de' }).root, { lang: 'de', dir: 'ltr' });
for (const seed of [{}, { _i18n_locale: '' }, { _i18n_locale: 42 }, { _i18n_locale: null }]) {
	const { window, root } = load(seed);
	assert.deepEqual(root, {}, JSON.stringify(seed));
	assert.equal(typeof window.setPageLocale, 'function');
}

console.log('[OK] page_locale: direction, refusals and the seeded locale.');

// ===== Named regions =====

{
	const calls = [];
	const region = (name) => ({
		removeAttribute: (attribute) => calls.push([name, 'remove', attribute]),
		setAttribute: (attribute, value) => calls.push([name, 'set', attribute, value])
	});
	const window = {};
	const document = {
		documentElement: {},
		querySelectorAll: (selector) =>
			selector === 'section[role="region"]' ? [region('a'), region('b')] : []
	};
	vm.runInContext(source, vm.createContext(withMutant({ window, document })));
	window.tellNamedRegions();
	// The role is taken away, then set again: that is what a screen reader hears.
	assert.deepEqual(calls, [
		['a', 'remove', 'role'],
		['a', 'set', 'role', 'region'],
		['b', 'remove', 'role'],
		['b', 'set', 'role', 'region']
	]);
}
