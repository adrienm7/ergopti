// tools/test/test-mutation-metrics-data-insights-lexical.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Words Card
 * DESCRIPTION:
 * Draws the lexical card of the real page and reads the vocabulary richness, the
 * mean word length, the top word and the histogram of word lengths.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { insightsPage, shown, card, label } = require('./support/metrics-data-insights-page.cjs');

const CHART = 'lexical_distribution_container';
const FIGURES = [
	'lexical_val',
	'lexical_unique',
	'lexical_total',
	'lexical_avg_len',
	'lexical_top'
];

const counts = (entries) =>
	Object.fromEntries(Object.entries(entries).map(([word, count]) => [word, { count }]));

function drawn(entries) {
	const page = insightsPage({ data: { w: counts(entries) } });
	page.run('render_lexical_kpi()');
	return page;
}

/** The width of every bar, as a share of the longest one. */
const widths = (page) =>
	[...page.html(CHART).matchAll(/height:100%;width:([\d.]+)%/g)].map((match) => Number(match[1]));

test('richness, mean length and top word come from words of two letters or more', () => {
	const page = drawn({
		de: 6,
		maison: 2,
		'😀😀': 2,
		a: 50,
		'': 9,
		zéro: 0,
		moins: -2,
		rien: undefined
	});
	assert.deepEqual(shown(page, ...FIGURES), [
		`30,0 ${label(page, 'unit_richness')}`,
		'3',
		'10',
		`2,80 ${label(page, 'col_chars')}`,
		'de (6)'
	]);
	assert.equal(card(page, 'lexical'), 'figures');
});

test('the histogram runs from two letters to fifteen and more', () => {
	const page = drawn({ de: 8, oui: 2, [`x`.repeat(15)]: 1, [`y`.repeat(20)]: 3 });
	const rows = page.rows(CHART);
	const chars = label(page, 'col_chars');
	assert.equal(rows.length, 14);
	assert.deepEqual(
		rows.map((row) => row[0]),
		[...Array.from({ length: 13 }, (_, i) => `${i + 2} ${chars}`), `15+ ${chars}`]
	);
	assert.deepEqual(
		rows.map((row) => row[2]),
		['8', '2', '0', '0', '0', '0', '0', '0', '0', '0', '0', '0', '0', '4']
	);
	assert.deepEqual(widths(page), [100, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 50]);
	assert.ok(page.html(CHART).includes(label(page, 'label_word_length_dist')));
	assert.match(page.html(CHART), /<\/tr><tr>/);
	// Each bar is drawn over its track.
	assert.equal(page.html(CHART).split('background:var(--subject-tint)').length, 15);
});

test('a fourteen letter word has its own bar', () => {
	const rows = drawn({ [`x`.repeat(14)]: 3 }).rows(CHART);
	assert.deepEqual([rows[12][2], rows[13][2]], ['3', '0']);
});

test('one word is enough, and the first of two equals stays the top one', () => {
	const page = drawn({ bb: 1, aa: 1 });
	assert.equal(page.text('lexical_top'), 'bb (1)');
	assert.equal(card(drawn({ ab: 1 }), 'lexical'), 'figures');
});

test('with no word the card reads zero and draws no histogram', () => {
	const page = drawn({ de: 3 });
	page.state.data.w = {};
	page.run('render_lexical_kpi()');
	assert.equal(page.html(CHART), '');
	assert.equal(card(page, 'lexical'), label(page, 'no_data'));
	assert.deepEqual(shown(page, ...FIGURES), [
		`0,0 ${label(page, 'unit_richness')}`,
		'0',
		'0',
		`0,00 ${label(page, 'col_chars')}`,
		'—'
	]);
});

test('a top word that is markup is written as text', () => {
	const page = drawn({ '<b>': 2 });
	assert.ok(page.html('lexical_top').startsWith('&lt;b&gt;'));
});

test('a single word typed once is wholly rich and fills its bar', () => {
	const page = drawn({ oui: 1 });
	assert.deepEqual(shown(page, 'lexical_val', 'lexical_avg_len'), [
		`100,0 ${label(page, 'unit_richness')}`,
		`3,00 ${label(page, 'col_chars')}`
	]);
	assert.equal(widths(page)[1], 100);
});
