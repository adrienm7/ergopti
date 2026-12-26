// tools/test/analyzer-comparer/duel-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Edges Of The Overview
 * DESCRIPTION:
 * The family list offers each family once beside « all », though the reader's
 * own layouts have none; a compared layout that is no longer shown stops being
 * compared, and does not come back with it. The families are listed in order,
 * the bounds not given are left empty, the leaders' names and the sort heads are
 * plain buttons, a sorted table keeps the focus on its head, and a failure of
 * the query compiler is not taken for a query that does not read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HOUSE, openEight, run } = require('./duel-helpers.cjs');
const { boxOf } = require('./state-helpers.cjs');
const { dom, read } = require('../lib/comparer-mount.cjs');

function checkFamilies(page) {
	const families = page.values('la-row-family');
	assert.equal(families.filter((id) => id === '').length, 1, 'only « all » has no family');
	assert.equal(new Set(families).size, families.length);
}

async function checkComparedLeaves(page) {
	assert.equal(page.$('la-frame-comp').value, 'bepo');
	const box = () => boxOf(page, 'bépo');
	await page.press(box());
	assert.equal(page.$('la-frame-comp').value, '');
	await page.press(box());
	assert.equal(page.$('la-frame-main').value, HOUSE);
	assert.equal(page.$('la-frame-comp').value, '');
}

function checkTiles(page) {
	for (const tile of page.all('#la-leaders .la-leader')) {
		assert.deepEqual(
			Array.from(tile.children, (part) => part.className),
			['', 'la-leader-value', 'la-leader-who']
		);
	}
}

function checkListsAndButtons(page) {
	const families = page.values('la-row-family').filter((id) => id !== '');
	assert.ok(families.length > 1);
	assert.deepEqual(families, families.slice().sort());
	assert.equal(page.$('la-row-min').value, '');
	assert.equal(page.$('la-row-max').value, '');
	const buttons = page.all('#la-leaders .la-leader-name');
	assert.ok(buttons.length > 0);
	for (const button of buttons) assert.equal(button.type, 'button');
}

/** A themed tab's table sorted by a head gives the focus back to that head. */
async function checkSortFocus(page) {
	await page.openView('bigrams');
	const table = () => page.$('la-table-bigrams');
	const head = () => table().querySelectorAll('button.la-sort')[2];
	for (const button of table().querySelectorAll('button.la-sort'))
		assert.equal(button.type, 'button');
	const key = head().dataset.sort;
	await page.press(head());
	assert.equal(head().dataset.sort, key);
	assert.equal(page.document.activeElement, head());
}

/** A family met last is still listed in its place. */
async function checkFamilyOrder(page) {
	const rows = JSON.parse(
		JSON.stringify(
			read('LAYOUT_ANALYSIS')
				.libraryLayouts()
				.find((l) => l.id === 'qwerty').rows
		)
	);
	page.comparer.compare([{ id: 'u_early', name: 'Early', family: 'aaa', rows }]);
	await page.settle();
	const families = page.values('la-row-family').filter((id) => id !== '');
	assert.equal(families[0], 'aaa');
}

async function checkCompilerFailure(page) {
	const E = read('LAYOUT_ANALYSIS');
	const { compileQuery } = E;
	const broken = new TypeError('broken compiler');
	E.compileQuery = () => {
		throw broken;
	};
	try {
		const query = page.$('la-row-query');
		query.value = 'mark > 0';
		assert.throws(
			() => query.dispatchEvent(new dom.Event('input', { bubbles: true })),
			(error) => error === broken
		);
	} finally {
		E.compileQuery = compileQuery;
	}
}

run('comparer overview edges', async () => {
	const page = await openEight([]);
	checkFamilies(page);
	checkTiles(page);
	checkListsAndButtons(page);
	await checkComparedLeaves(page);
	await checkSortFocus(page);
	await checkFamilyOrder(page);
	await checkCompilerFailure(page);
});
