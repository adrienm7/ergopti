// tools/test/analyzer-comparer/bug-store-filters.test.cjs

/**
 * ==============================================================================
 * MODULE: Saved Filters and a Host Store
 * DESCRIPTION:
 * A host that keeps the reader's own layouts answers after the page has drawn
 * its filter lists. A saved « my layouts » filter was then dropped, the choice
 * not being listed yet: it now holds until the store answers, and only a value
 * that is still not listed then falls back to every layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');

const MINE = { id: 'mine', name: 'Mine', rows: { KeyA: ['a', 'A', null, null] } };

async function open(answer) {
	const page = await mount({
		saved: { table: { origin: 'user' }, pick: { origin: 'user' } },
		host: { store: { list: () => answer } }
	});
	await page.settle();
	return page;
}

async function main() {
	let deliver;
	const page = await open(new Promise((resolve) => (deliver = resolve)));
	deliver([MINE]);
	await page.settle();
	assert.equal(page.$('la-row-origin').value, 'user');
	assert.equal(page.$('la-pick-origin').value, 'user');

	const empty = await open(Promise.resolve([]));
	assert.equal(empty.$('la-row-origin').value, '', 'a filter nothing offers is dropped');

	let refuse;
	const broken = await open(new Promise((_resolve, reject) => (refuse = reject)));
	refuse(new Error('disk'));
	await broken.settle();
	await broken.openView('table');
	assert.ok(broken.all('#la-table tbody tr').length > 0, 'a failed store hides no layout');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
