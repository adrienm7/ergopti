// tools/test/analyzer-comparer/details-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Edges Of One Layout's Figures
 * DESCRIPTION:
 * What « One layout » shows at its limits: a difference of nothing written without a sign, the layout
 * opened while it was the compared one, an incomplete layout's flag, the travel
 * table's rank sort, a key the layout has no row for and a two-modifier level.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const { plain, libraryLayout, variant, names, mountFigures } = require('./details-helpers.cjs');

/** Against a copy of itself every key's difference is nothing, written unsigned. */
async function checkNoDifference() {
	await mount({ saved: { selected: ['qwerty'] } });
	const page = await mount({
		host: { layouts: [variant('twin', 'Twin', {})] },
		search: '?details=qwerty&versus=twin&tab=fingers',
		saved: { selected: ['qwerty', 'twin'] }
	});
	await page.openView('details');
	await page.press('la-heat-diff');
	const written = page
		.$('la-heat-table')
		.querySelectorAll('tbody tr')
		.map((tr) => tr.querySelectorAll('td').at(-1).textContent);
	assert.ok(written.length > 30);
	for (const value of written) assert.match(value, /^0\./);
}

/** A bar opens its layout; the one compared with stops being compared. */
async function checkOpenTheCompared(page) {
	await page.openView('fingers');
	const flag = page.$('la-hands').querySelector('.la-incomplete .la-chart-name');
	assert.match(flag.textContent, /incomplete/, 'the flag is part of the name button');
	const travel = () => page.$('la-travel-table');
	await page.openView('rows');
	const before = names(travel());
	await page.press(travel().querySelector('button[data-sort="rank"]'));
	assert.deepEqual(names(travel()), [...before].reverse());
	await page.openView('fingers');
	const bepo = libraryLayout('bepo').name;
	const button = page
		.$('la-hands')
		.querySelectorAll('.la-chart-name')
		.find((b) => b.firstChild.textContent === bepo);
	await page.press(button);
	assert.equal(page.$('la-frame-main').value, 'bepo');
	assert.notEqual(page.$('la-frame-comp').value, 'bepo');
}

/** Several boards show values, never signed: they are no difference. */
async function checkBoards(page) {
	await page.openView('heatmaps');
	const cells = page
		.$('la-heats')
		.querySelectorAll('tbody tr')
		.map((tr) => tr.querySelectorAll('td').at(-1).textContent);
	assert.ok(cells.length > 30);
	assert.ok(cells.every((text) => !text.startsWith('+')));
}

/** A level holding two modifiers names both; a key without a row types nothing. */
async function checkSparseLevels() {
	const qwerty = libraryLayout('qwerty');
	const { Backquote, ...rows } = qwerty.rows;
	const layout = {
		id: 'sparse',
		name: 'Sparse',
		origin: 'user',
		rows: Object.fromEntries(Object.entries(rows).map(([code, cells]) => [code, [...cells, null]])),
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['altgr'] },
			{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
			{ id: 'both', hold: ['altgr', 'mod3'] }
		],
		modifiers: {
			altgr: { label: 'Alt II', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			mod3: { label: 'Trois', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] }
		}
	};
	const page = await mount({
		host: { layouts: [layout] },
		search: '?details=sparse',
		saved: { selected: ['sparse'] }
	});
	await page.openView('details');
	const options = page.$('la-heat-level').querySelectorAll('option');
	assert.equal(options.at(-1).textContent, 'Alt II + Trois');
	const keys = page
		.$('la-heat-table')
		.querySelectorAll('tbody th')
		.map((th) => th.textContent);
	assert.ok(keys.includes('Backquote'), 'a key without a row is named by its code');
}

/** A click on the compared layout's row details it, compared with nothing. */
async function checkRowOfTheCompared() {
	const page = await mount({
		search: '?details=qwerty&versus=bepo&tab=fingers',
		saved: { selected: ['qwerty', 'bepo'] }
	});
	await page.press(page.one('#view_fingers tr.la-versus'));
	assert.equal(page.$('la-frame-main').value, 'bepo');
	assert.equal(page.$('la-frame-comp').value, '');
}

/** A numeric column sorts its largest first when chosen, the rank column too. */
async function checkTravelRankSort() {
	const page = await mount({ saved: { selected: ['qwerty', 'bepo', 'ergol'] } });
	await page.openView('rows');
	const head = (key) => page.one(`#la-travel-table thead button[data-sort="${key}"]`);
	await page.press(head('name'));
	await page.press(head('rank'));
	const cell = head('rank').closest('th');
	assert.equal(cell.getAttribute('aria-sort'), 'descending');
}

async function main() {
	const { page } = await mountFigures();
	await checkBoards(page);
	await checkOpenTheCompared(page);
	await checkNoDifference();
	await checkSparseLevels();
	await checkRowOfTheCompared();
	await checkTravelRankSort();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
