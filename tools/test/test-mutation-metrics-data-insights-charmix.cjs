// tools/test/test-mutation-metrics-data-insights-charmix.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Character Mix Card
 * DESCRIPTION:
 * Draws the character mix card of the real page and reads the count and share of
 * each category, the dominant one and the stacked bar.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	insightsPage,
	shown,
	card,
	label,
	words
} = require('./support/metrics-data-insights-page.cjs');

const BAR = 'charmix_bar_container';
const KINDS = ['letter', 'digit', 'punct', 'space', 'other'];
const NAMES = ['letters', 'digits', 'punct', 'spaces', 'other'];
const IDS = KINDS.map((kind) => `charmix_${kind}`);

/** One day holding the counts of the five categories, in their order. */
function drawn(...counts) {
	const app = Object.fromEntries(KINDS.map((kind, i) => [`char_${kind}`, counts[i]]));
	const page = insightsPage({ days: { '2026-09-01': { a: app }, '2026-09-02': { a: {} } } });
	page.run('render_charmix_kpi()');
	return page;
}

const name = (page, index) => label(page, `charmix_${NAMES[index]}`);

/** Each segment of the bar as its tooltip, width and inline words. */
const segments = (page) =>
	[
		...page.html(BAR).matchAll(/<div title="([^"]*)" style="flex-basis:([\d.]+)%">(.*?)<\/div>/g)
	].map(([, title, width, inline]) => [words(title), Number(width), words(inline)]);

test('each category reads its count and its share of the whole', () => {
	const page = drawn(100, 6, 5, 39, 0);
	assert.deepEqual(shown(page, ...IDS), [
		'100 (66,7 %)',
		'6 (4,0 %)',
		'5 (3,3 %)',
		'39 (26,0 %)',
		'0 (0,0 %)'
	]);
	assert.equal(page.text('charmix_val'), `67 % ${name(page, 0).toLowerCase()}`);
	assert.equal(card(page, 'charmix'), 'figures');
});

test('a segment wide enough carries its name, an empty category none', () => {
	const page = drawn(50, 6, 5, 39, 0);
	assert.deepEqual(segments(page), [
		[`${name(page, 0)} 50,00 %`, 50, `${name(page, 0)} 50 %`],
		[`${name(page, 1)} 6,00 %`, 6, `${name(page, 1)} 6 %`],
		[`${name(page, 2)} 5,00 %`, 5, ''],
		[`${name(page, 3)} 39,00 %`, 39, `${name(page, 3)} 39 %`]
	]);
	const aria = words(/aria-label="([^"]*)"/.exec(page.html(BAR))[1]);
	assert.equal(
		aria,
		segments(page)
			.map(([title]) => title)
			.join(', ')
	);
	assert.ok(page.text(BAR).includes(label(page, 'label_charmix_dist').replace('%s', '100')));
	assert.match(page.html(BAR), /<\/div><div title=/);
});

test('the dominant category is named, the first of two equals', () => {
	for (const [counts, index, share] of [
		[[1, 3, 0, 0, 0], 1, 75],
		[[0, 0, 0, 0, 1], 4, 100],
		[[2, 2, 0, 0, 0], 0, 50]
	]) {
		const page = drawn(...counts);
		assert.equal(page.text('charmix_val'), `${share} % ${name(page, index).toLowerCase()}`);
	}
});

test('with no character every line is a dash and the bar is removed', () => {
	const page = drawn(1, 0, 0, 0, 0);
	page.context.metrics_manifest = {};
	page.run('render_charmix_kpi()');
	assert.deepEqual(shown(page, ...IDS, 'charmix_val'), ['—', '—', '—', '—', '—', '—']);
	assert.equal(page.html(BAR), '');
	assert.equal(card(page, 'charmix'), label(page, 'no_data'));
});

test('a single character is a whole share, and a tiny category keeps its segment', () => {
	const one = drawn(1, 0, 0, 0, 0);
	assert.equal(one.text('charmix_letter'), '1 (100,0 %)');
	assert.equal(card(one, 'charmix'), 'figures');
	assert.deepEqual(
		segments(drawn(199, 1, 0, 0, 0)).map(([, width]) => width),
		[99.5, 0.5]
	);
});
