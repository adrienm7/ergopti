// tools/test/lib/hotstring-import-check.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Checks
 * DESCRIPTION:
 * What the import gates share: comparing values of the library, which runs in
 * its own vm realm, and a parse result made by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** A value without its prototypes. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/** Compares values, not prototypes: the library runs in its own vm realm. */
const same = (actual, expected, message) =>
	assert.deepEqual(plain(actual), plain(expected), message);

/** The parse result of [trigger, output, category] rows. */
const fakeResult = (items) => ({
	format: 'csv',
	source: 'test.csv',
	skipped: [],
	warnings: [],
	items: items.map(([trigger, output, category]) => ({
		trigger,
		output,
		template: false,
		flags: { is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false },
		category: category ? [category] : [],
		label: '',
		where: '',
		lookalikes: []
	}))
});

module.exports = { plain, same, fakeResult };
