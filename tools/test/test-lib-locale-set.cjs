// tools/test/test-lib-locale-set.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Locales List Test
 * DESCRIPTION:
 * Reads planted locale orders: a list of codes once each is served frozen with
 * its count, and any other content stops the tool that asked.
 *
 * ROOT CAUSE ENCODED:
 * The guard of the list had no test: an empty list or a code written twice would
 * have made every per-language check pass over too few languages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');

const SCRIPT = require.resolve('../lib/text/locale-set.cjs');
const ORDER_FILE = repoPaths.abs('i18n', 'data', 'locale_order.json');
const real = fs.readFileSync;

/** Loads the list afresh with a planted order. */
function load(order) {
	fs.readFileSync = (file, ...rest) =>
		file === ORDER_FILE ? JSON.stringify({ order }) : real(file, ...rest);
	delete require.cache[SCRIPT];
	try {
		return require(SCRIPT);
	} finally {
		fs.readFileSync = real;
		delete require.cache[SCRIPT];
	}
}

const { LOCALE_CODES, LOCALE_COUNT } = load(['fr', 'en']);
assert.deepEqual([LOCALE_CODES, LOCALE_COUNT], [['fr', 'en'], 2]);
assert.ok(Object.isFrozen(LOCALE_CODES));
assert.equal(load(['en']).LOCALE_COUNT, 1);
for (const order of [undefined, 'fr', {}, [], ['fr', 'en', 'fr']])
	assert.throws(() => load(order), {
		message: 'locale_order.json must list each shipped locale once'
	});

console.log('[OK] shipped locales: each code once, and nothing else is served.');
