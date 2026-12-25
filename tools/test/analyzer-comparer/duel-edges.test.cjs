// tools/test/analyzer-comparer/duel-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Edges Of The Overview
 * DESCRIPTION:
 * The family list offers each family once beside « all », though the reader's
 * own layouts have none; a compared layout that is no longer shown stops being
 * compared, and does not come back with it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HOUSE, openEight, run } = require('./duel-helpers.cjs');
const { boxOf } = require('./state-helpers.cjs');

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

run('comparer overview edges', async () => {
	const page = await openEight([]);
	checkFamilies(page);
	checkTiles(page);
	await checkComparedLeaves(page);
});
