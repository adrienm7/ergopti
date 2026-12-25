// tools/test/analyzer-comparer/analysers-ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Other Analysers Sorting And Ranks
 * DESCRIPTION:
 * The sorting of each column, the rank view and the summary of who the
 * analysers put first, in comparer/analyser_tab.js.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { word, drain, layout, open, scoredView, run } = require('./analysers-view.cjs');

/** A view's very first sort, on a higher-is-better column, says its order. */
function firstSort() {
	const view = scoredView([layout('a', [70, 3], [2, 30]), layout('b', [90, 1], [3, 10])]);
	view.sortButton('kla.official').click();
	assert.deepEqual(view.sorted(), ['kla.official descending']);
}

function sorting() {
	const view = scoredView([
		layout('a', [70, 3], [2, 30]),
		layout('b', [90, 1], [3, 10]),
		layout('c', [80, 2], [1, 20])
	]);
	const order = () =>
		view
			.names()
			.map((n) => n.slice(-1))
			.join('');
	assert.equal(order(), 'abc');
	assert.deepEqual(view.sorted(), []);
	// The first sort of the view is on a lower-is-better column here.
	for (const [key, expected, aria] of [
		['carpalx.official', 'cab', 'ascending'],
		['carpalx.official', 'bac', 'descending'],
		['kla.official', 'bca', 'descending'],
		['kla.official', 'acb', 'ascending'],
		['kla.official', 'bca', 'descending'],
		['kla.official', 'acb', 'ascending'],
		// Another column starts with its best, whatever the last one did.
		['kla.custom', 'acb', 'descending'],
		['kla.custom', 'bca', 'ascending'],
		['carpalx.custom', 'bca', 'ascending'],
		['kla.custom', 'acb', 'descending'],
		// The same analyser's other fingering is another column.
		['kla.official', 'bca', 'descending']
	]) {
		const button = view.sortButton(key);
		button.focus();
		button.click();
		assert.equal(order(), expected, key);
		assert.deepEqual(view.sorted(), [`${key} ${aria}`], `${key} ${expected}`);
		// The keyboard stays on the column it sorted, in the header drawn again.
		assert.notEqual(view.sortButton(key), button);
		assert.equal(document.activeElement, view.sortButton(key));
	}

	// Sorting while some layouts are still unscored keeps every row.
	const partial = open();
	partial.show(true);
	drain();
	partial.compare([layout('a', 1, 1), layout('b', 2, 2)]);
	partial.sortButton('carpalx.official').click();
	assert.deepEqual(partial.names(), ['Name a', 'Name b']);
}

function rankView() {
	const view = scoredView([
		layout('a', [90, 1], 2, { kla: 'close' }),
		layout('b', [80, 2], 1),
		layout('c', [90, 3], 3),
		layout('d', [NaN, 4], 4)
	]);
	view.choose('ranks');
	assert.equal(view.one('select').value, 'ranks');
	assert.equal(view.caption(), word('ranks_caption'));
	assert.equal(
		view.one('section.la-table-wrap').getAttribute('aria-label'),
		`${word('title')} · ${word('view_ranks')}`
	);
	const read = (cell) => [
		cell.textContent,
		cell.className,
		cell.style.getPropertyValue('--la-share'),
		cell.getAttribute('title')
	];
	const rank = 'la-num la-cell la-cell-rank';
	const strong = `${rank} la-cell-strong`;
	// Higher is better, ties share a rank; the worst rank of all is 4.
	assert.deepEqual(
		['a', 'b', 'c'].map((id) => read(view.cells(id)[0])),
		[
			['1', strong, '100%', `High (Official): 90.0% · ${word('fidelity.close')}`],
			['3', rank, '33%', 'High (Official): 80.0%'],
			['1', strong, '100%', `High (Official): 90.0%`]
		]
	);
	assert.deepEqual(
		['a', 'b', 'c', 'd'].map((id) => view.cells(id)[1].textContent),
		['4', '3', '2', '1']
	);
	assert.equal(
		view.cells('a')[1].getAttribute('title'),
		`High (Yours): 1.0% · ${word('fidelity.close')}`
	);
	assert.equal(view.cells('a')[1].style.getPropertyValue('--la-share'), '0%');
	// Lower is better.
	assert.deepEqual(
		['a', 'b', 'c', 'd'].map((id) => view.cells(id)[2].textContent),
		['2', '1', '3', '4']
	);
	// No finite value, no rank; no score, no rank.
	assert.deepEqual(read(view.cells('d')[0]).slice(0, 2), ['NaN%', 'la-num']);
	assert.deepEqual(read(view.cells('a')[4]).slice(0, 2), [`SFB 5.0% · Rolls 6.0%`, 'la-num']);
}

function rankShades() {
	const rank = 'la-num la-cell la-cell-rank';
	const strong = `${rank} la-cell-strong`;
	const read = (cell) => [
		cell.textContent,
		cell.className,
		cell.style.getPropertyValue('--la-share')
	];
	// The view holds through a new draw.
	const view = scoredView([layout('a', 2, 1), layout('b', 1, 2)]);
	view.choose('ranks');
	view.sortButton('kla.custom').click();
	assert.equal(view.one('select').value, 'ranks');
	assert.equal(view.cells('a')[0].textContent, '1');

	// The share of dark ink starts at 0.55: rank 10 of 21.
	const many = scoredView(Array.from({ length: 21 }, (_, i) => layout(`l${i}`, 100 - i, i)));
	many.choose('ranks');
	assert.equal(many.cells('l9')[0].className, strong);
	assert.equal(many.cells('l10')[0].className, rank);

	// A lone rank is the darkest.
	const lone = scoredView([layout('a', 1, 1)]);
	lone.choose('ranks');
	assert.deepEqual(read(lone.cells('a')[0]), ['1', strong, '100%']);

	// Nothing scored yet: the cells wait.
	const waiting = open();
	waiting.compare([layout('a', 1, 1)]);
	waiting.choose('ranks');
	assert.equal(waiting.cells('a')[0].textContent, '…');
}

function summaries() {
	// b is first for the lower analyser, c for the higher and d for none; e ties c.
	// The custom values put d first: only the official ones count.
	const view = scoredView([
		layout('b', [10, 0], 1),
		layout('c', [90, 0], 5),
		layout('d', [20, 99], 6),
		layout('e', [90, 0], 1)
	]);
	const expected = {
		count: 2,
		firsts: [
			{ name: 'Name e', value: 2 },
			{ name: 'Name b', value: 1 },
			{ name: 'Name c', value: 1 }
		]
	};
	assert.deepEqual(view.tab.summary(), expected);
	// Sorting the table leaves the ranking's order to the ties.
	view.sortButton('kla.official').click();
	assert.deepEqual(view.names(), ['Name c', 'Name e', 'Name d', 'Name b']);
	assert.deepEqual(view.tab.summary(), expected);
}

run('analysers ranking', [firstSort, sorting, rankView, rankShades, summaries]);
