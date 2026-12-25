// tools/test/analyzer-comparer/duel-actions.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Overview Actions
 * DESCRIPTION:
 * What the overview does when used: the empty bounds and a blank query filter
 * nothing, a tile's name opens that layout, and a layout detailed while it is
 * the comparison is no longer compared with itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HOUSE, openEight, run } = require('./duel-helpers.cjs');

async function checkBlankFilters(page) {
	assert.equal(page.$('la-row-min').value, '');
	assert.equal(page.$('la-row-max').value, '');
	await page.choose('la-row-query', '   ');
	assert.equal(page.chartRows().length, page.results.length);
	assert.equal(page.text('la-row-query-status'), '');
	await page.choose('la-row-query', '');
}

async function checkSameLayoutTwice(page) {
	assert.equal(page.$('la-frame-main').value, HOUSE);
	assert.equal(page.$('la-frame-comp').value, 'bepo');
	await page.choose('la-frame-main', 'bepo');
	assert.equal(page.$('la-frame-main').value, 'bepo');
	assert.equal(page.$('la-frame-comp').value, '');
	assert.equal(page.all('#la-chart .la-versus').length, 0);
}

async function checkTileOpens(page) {
	const names = Array.from(page.all('#la-leaders .la-leader-name'));
	const button = names[0];
	const result = page.results.find((r) => r.layout.name === button.textContent);
	await page.press(button);
	assert.equal(page.$('la-frame-main').value, result.layout.id);
	assert.equal(page.$('la-tab-details').getAttribute('aria-current'), 'page');
	assert.equal(page.$('view_details').hidden, false);
}

run('comparer overview actions', async () => {
	const page = await openEight([]);
	await checkBlankFilters(page);
	await checkSameLayoutTwice(page);
	await checkTileOpens(page);
});
