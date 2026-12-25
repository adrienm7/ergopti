// tools/test/analyzer-comparer/table-folding.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Folded Families
 * DESCRIPTION:
 * Drives « Fold » on the overview's ranking: each family shows its best member,
 * a button shows the others, and a pinned member stands apart.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const { S, nameOf, names, rowOf, mountRanking } = require('./table-helpers.cjs');

/** The families of the ranking, and what the table shows folded. */
function familiesOf({ byName, all }) {
	const family = ['=Mine', 'a;b', 'q"uote'].sort((a, b) => byName(a).rank - byName(b).rank);
	const [best, ...others] = family;
	const without = all.filter((n) => !others.includes(n));
	// The library's own family among the compared layouts: two of them, one per variant.
	const library = read('LAYOUT_ANALYSIS').libraryLayouts();
	const familyOf = (name) =>
		(library.find((l) => l.id === byName(name).layout.id) || {}).family || '';
	const pair = all.filter(
		(n) => familyOf(n) && all.filter((other) => familyOf(other) === familyOf(n)).length === 2
	);
	assert.equal(pair.length, 2);
	const folded = without.filter((n) => n !== pair[1]);
	const [pairLast] = pair.slice(1);
	return { best, others, pair, folded, pairLast };
}

/** Checks the fold button of the best member, open or closed. */
function checkButton(page, best, open) {
	const button = rowOf(page, best).querySelector('.la-fold');
	assert.equal(button.type, 'button');
	assert.equal(button.dataset.family, 'zfam');
	assert.equal(button.dataset.count, '+2');
	assert.equal(button.getAttribute('aria-expanded'), String(open));
	assert.equal(
		button.getAttribute('aria-label'),
		S(`layout_analysis.table.${open ? 'collapse' : 'expand'}`, { count: 2, name: best })
	);
	assert.equal(button.title, button.getAttribute('aria-label'));
}

const foldButton = (page, name) => rowOf(page, name).querySelector('.la-fold');
const shapeOf = (element) => element.querySelector('path').getAttribute('d');

/** « Fold »: each family shows its best member only. */
async function foldOn(page, { best, folded }) {
	const toggle = page.$('la-table-fold');
	assert.equal(toggle.checked, false);
	assert.equal(page.all('.la-fold').length, 0, 'no fold button while unfolded');
	await page.press(toggle);
	assert.equal(page.saved().table.fold, true);
	assert.equal(page.$('la-table-fold').checked, true);
	assert.deepEqual(names(page), folded);
	assert.equal(page.all('.la-fold').length, 2);
	assert.equal(page.all('.la-row-member').length, 0);
	checkButton(page, best, false);
}

/** Its button opens the family and closes it again. */
async function foldButtonOpens(page, { all, best, others, pair }) {
	const closedShape = shapeOf(foldButton(page, best));
	// Its keys and clicks stay on the button.
	const heard = [];
	for (const type of ['keydown', 'click'])
		rowOf(page, best).addEventListener(type, () => heard.push(type));
	await page.fire(foldButton(page, best), 'keydown', { key: ' ' });
	await page.press(foldButton(page, best));
	assert.deepEqual(heard, []);
	assert.equal(page.one('#view_table').hidden, false);
	checkButton(page, best, true);
	assert.equal(
		page.document.activeElement,
		foldButton(page, best),
		'the focus stays on the fold button'
	);
	assert.deepEqual(
		names(page),
		all.filter((n) => n !== pair[1])
	);
	assert.deepEqual(
		page.all('.la-row-member').map(nameOf),
		all.filter((n) => others.includes(n))
	);
	const openShape = foldButton(page, best).querySelector('path').getAttribute('d');
	const row = rowOf(page, best);
	const icons = [
		row.querySelector('.la-pin path').getAttribute('d'),
		row.querySelector('.la-edit path').getAttribute('d'),
		closedShape,
		openShape
	];
	assert.ok(icons.every(Boolean), 'every button has a picture');
	assert.equal(new Set(icons).size, 4, 'four different pictures');

	return closedShape;
}

/** An open family stays open while « Fold » is off and on again. */
async function foldAgain(page, { best, folded }, closedShape) {
	// An unfolded family shows its members again while « Fold » is off, unmarked.
	await page.press(page.$('la-table-fold'));
	assert.equal(page.all('.la-row-member').length, 0);
	assert.equal(page.all('.la-fold').length, 0);
	await page.press(page.$('la-table-fold'));
	checkButton(page, best, true);
	await page.press(foldButton(page, best));
	checkButton(page, best, false);
	assert.equal(foldButton(page, best).querySelector('path').getAttribute('d'), closedShape);
	assert.deepEqual(names(page), folded);
}

/** A pinned member leaves its family: the rest fold among themselves. */
async function foldWithPins(page, all, { best, others, pair }) {
	// A pinned member leaves its family: it stays, and the rest fold among themselves.
	await page.press(page.$('la-table-fold'));
	await page.press(rowOf(page, best).querySelector('.la-pin'));
	await page.press(page.$('la-table-fold'));
	const [next, last] = others;
	assert.deepEqual(
		names(page),
		[best].concat(all.filter((n) => n !== best && n !== last && n !== pair[1]))
	);
	assert.equal(rowOf(page, best).querySelector('.la-fold'), null);
	const nextFold = foldButton(page, next);
	assert.equal(nextFold.dataset.count, '+1');
	await page.press(nextFold);
	const members = page.all('.la-row-member').map(nameOf);
	assert.ok(members.includes(last) && !members.includes(next));
	assert.ok(!members.includes(best), 'the pinned row on top is no family member');
	await page.press(rowOf(page, next).querySelector('.la-fold'));
	// Pinned down to one member, a family has nothing to fold.
	await page.press(page.$('la-table-fold'));
	await page.press(rowOf(page, last).querySelector('.la-pin'));
	await page.press(page.$('la-table-fold'));
	assert.equal(rowOf(page, next).querySelector('.la-fold'), null);
	await page.press(page.$('la-table-fold'));
	await page.press(rowOf(page, best).querySelector('.la-pin'));
	await page.press(rowOf(page, last).querySelector('.la-pin'));
	assert.deepEqual(names(page), all);
}

async function folding() {
	const state = await mountRanking();
	const { page, all } = state;
	const families = familiesOf(state);
	await foldOn(page, families);
	const closedShape = await foldButtonOpens(page, { all, ...families });
	await foldAgain(page, families, closedShape);
	await foldWithPins(page, all, families);
}

async function main() {
	await folding();
	console.log('OK analyzer-comparer/table-folding');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
