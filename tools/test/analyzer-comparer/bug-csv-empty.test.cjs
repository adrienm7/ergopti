// tools/test/analyzer-comparer/bug-csv-empty.test.cjs

/**
 * ==============================================================================
 * MODULE: No Table to Download
 * DESCRIPTION:
 * With every row filtered out, the CSV button stayed enabled and its click
 * failed with « no ranking drawn », saying nothing. It is disabled while the
 * table shows no row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');

async function main() {
	const page = await mount();
	await page.openView('table');
	const button = page.$('la-table-csv');
	assert.equal(button.disabled, false);
	await page.choose('la-row-name', 'zzzz');
	assert.equal(page.all('#la-table tbody tr button').length, 0);
	assert.equal(button.disabled, true);
	await page.choose('la-row-name', '');
	assert.equal(button.disabled, false);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
