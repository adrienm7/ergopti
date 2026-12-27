// tools/test/test-mutation-metrics-data-insights-bigrams.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Ergonomic Bigram Card
 * DESCRIPTION:
 * Draws the same-hand bigram card of the real page on a QWERTY layout and reads
 * the shares of rolls, lateral stretches and scissors and their sorted table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	insightsPage,
	shown,
	card,
	head,
	firstCells,
	label
} = require('./support/metrics-data-insights-page.cjs');

const TABLE = 'ergo_bigram_table_container';
const SHARES = ['ergo_shu_val', 'ergo_roll_in_pct', 'ergo_roll_out_pct'];
const RARE = ['ergo_lsb_pct', 'ergo_scissor_pct'];

const counts = (entries) =>
	Object.fromEntries(Object.entries(entries).map(([pair, count]) => [pair, { count }]));

function drawn(entries, layout) {
	const page = insightsPage({ data: { bg: counts(entries) } });
	if (layout) page.context.keycode_layout = layout;
	page.run('render_ergo_bigram_kpi()');
	return page;
}

/** The kinds the table gives a pair, in row order. */
const kinds = (page, pair) =>
	page
		.rows(TABLE)
		.filter((row) => row[0] === pair)
		.map((row) => row[2]);

test('inward and outward rolls are shares of every two-key pair', () => {
	// « as » goes pinky to ring, « sa » back, « fg » one finger, « ah » two hands.
	const page = drawn({ as: 40, sa: 10, fg: 20, ah: 20, aa: 10 });
	assert.deepEqual(shown(page, ...SHARES), ['50,0 % SHU', '40,0 %', '10,0 %']);
	assert.deepEqual(shown(page, ...RARE), ['0,00 %', '0,00 %']);
	assert.equal(card(page, 'ergo_bigram'), 'figures');
	assert.deepEqual(page.rows(TABLE), [
		['as', '40', label(page, 'lbl_roll_in')],
		['sa', '10', label(page, 'lbl_roll_out')]
	]);
});

test('a capital pair counts as its keys', () => {
	const page = drawn({ AS: 3 });
	assert.deepEqual(shown(page, ...SHARES), ['100,0 % SHU', '100,0 %', '0,0 %']);
});

test('a key a column and a half from its finger is a lateral stretch', () => {
	// « b » sits exactly 1.5 columns from the home of its finger, « g » only one.
	assert.deepEqual(shown(drawn({ ab: 1, ag: 3 }), ...RARE), ['25,00 %', '0,00 %']);
	assert.deepEqual(shown(drawn({ ba: 1, ga: 1 }), ...RARE), ['50,00 %', '0,00 %']);
	assert.deepEqual(kinds(drawn({ ab: 5 }), 'ab'), ['LSB', label(drawn({}), 'lbl_roll_in')]);
});

test('a scissor crosses two rows with the shorter finger below', () => {
	for (const [pair, expected] of [
		['3a', '100,00 %'],
		['a3', '100,00 %'],
		['4s', '100,00 %'],
		['s4', '100,00 %'],
		['1s', '0,00 %'],
		['s1', '0,00 %'],
		['4d', '0,00 %'],
		['qz', '0,00 %'],
		['qs', '0,00 %'],
		// The index finger is shorter than the middle one.
		['3f', '100,00 %']
	])
		assert.equal(drawn({ [pair]: 2 }).text('ergo_scissor_pct'), expected, pair);
	const page = drawn({ a3: 5 });
	assert.ok(kinds(page, 'a3').includes(label(page, 'lbl_scissors')));
});

test('thumbs, unknown characters and longer sequences are not counted', () => {
	const layout = { 0: 'a', 1: 's', 49: ' ', 99: 'd' };
	const page = drawn({ as: 1, 'a ': 7, ' a': 7, a9: 7, '9a': 7, asd: 7, a: 7 }, layout);
	assert.deepEqual(shown(page, ...SHARES), ['100,0 % SHU', '100,0 %', '0,0 %']);
});

test('the layout of the host replaces the built-in one', () => {
	const page = drawn({ xy: 4, as: 4 }, { 0: 'x', 1: 'y', 2: 'ab' });
	assert.deepEqual(firstCells(page, TABLE), ['xy']);
	// An empty host layout falls back to the built-in one.
	assert.deepEqual(firstCells(drawn({ as: 4 }, {}), TABLE), ['as']);
});

test('a pair never typed or with a negative count is no row and no share', () => {
	const page = drawn({ as: 2, sa: 0, sd: -4, ds: undefined });
	assert.equal(page.text('ergo_shu_val'), '100,0 % SHU');
	assert.deepEqual(firstCells(page, TABLE), ['as']);
});

test('with nothing to count the card says so and keeps no table', () => {
	const page = drawn({ as: 2 });
	page.state.data.bg = {};
	page.run('render_ergo_bigram_kpi()');
	assert.equal(page.html(TABLE), '');
	assert.equal(card(page, 'ergo_bigram'), label(page, 'no_data'));
	assert.deepEqual(shown(page, ...SHARES, ...RARE), [
		'0,0 % SHU',
		'0,0 %',
		'0,0 %',
		'0,00 %',
		'0,00 %'
	]);
});

test('the table keeps the eight most typed pairs of each family', () => {
	// Nine inward rolls, nine outward ones; the rarest of each is left out.
	const rolls = ['as', 'sd', 'df', 'qw', 'we', 'er', 'zx', 'xc', 'qe'];
	const entries = {};
	[...rolls.entries()].reverse().forEach(([rank, pair]) => {
		entries[pair] = 100 - rank;
		entries[[...pair].reverse().join('')] = 50 - rank;
	});
	const listed = firstCells(drawn(entries), TABLE);
	assert.deepEqual(
		listed.filter((pair) => rolls.includes(pair)),
		rolls.slice(0, 8)
	);
	assert.equal(listed.length, 16);
	assert.ok(!listed.includes('eq'));
});

test('a ninth stretch and a ninth scissor are left out, the rarest first', () => {
	const stretched = ['ab', 'sb', 'db', 'qb', 'wb', 'eb', 'zb', 'xb', 'bs'];
	const scissored = ['3a', '4a', '4s', '2a', '5a', '5s', 'a3', 'a4', 's4'];
	for (const [family, pairs] of [
		['LSB', stretched],
		['lbl_scissors', scissored]
	]) {
		// Typed rarest first, so that only the sort picks the eight kept.
		const typed = pairs.map((pair, rank) => [pair, 100 - rank]).reverse();
		const page = drawn(Object.fromEntries(typed));
		const kind = family === 'LSB' ? family : label(page, family);
		const listed = page.rows(TABLE).filter((row) => row[2] === kind);
		assert.deepEqual(
			listed.map((row) => row[0]),
			pairs.slice(0, 8),
			family
		);
	}
});

test('the table sorts by count, pair or kind, and reverses on a second click', () => {
	const page = drawn({ sd: 5, as: 9, fd: 7 });
	const sort = (column) => {
		page.context.sort_ergo_bigram_table(column);
		return firstCells(page, TABLE);
	};
	const announced = () => head(page, TABLE).map((cell) => cell.order);
	assert.deepEqual(firstCells(page, TABLE), ['as', 'fd', 'sd']);
	assert.deepEqual(announced(), [null, 'descending', null]);
	assert.deepEqual(
		head(page, TABLE).map((cell) => [cell.title, cell.align, cell.action]),
		[
			[`${label(page, 'errors_table_bigram')} ↕`, 'start', "sort_ergo_bigram_table('pair')"],
			[`${label(page, 'errors_table_occ')} ↓`, 'end', "sort_ergo_bigram_table('count')"],
			[`${label(page, 'col_kind')} ↕`, 'center', "sort_ergo_bigram_table('kind')"]
		]
	);
	assert.deepEqual(sort('count'), ['sd', 'fd', 'as']);
	assert.deepEqual(announced(), [null, 'ascending', null]);
	assert.ok(head(page, TABLE)[1].title.endsWith('↑'));
	assert.deepEqual(sort('pair'), ['as', 'fd', 'sd']);
	assert.deepEqual(announced(), ['ascending', null, null]);
	assert.deepEqual(sort('pair'), ['sd', 'fd', 'as']);
	// « fd » is the only outward roll: the two kinds order it first or last.
	const inward = label(page, 'lbl_roll_in');
	const outward = label(page, 'lbl_roll_out');
	const rising = inward.localeCompare(outward) < 0;
	assert.equal(sort('kind').indexOf('fd'), rising ? 2 : 0);
	assert.deepEqual(announced(), [null, null, 'ascending']);
	assert.equal(sort('kind').indexOf('fd'), rising ? 0 : 2);
	assert.deepEqual(sort('count'), ['as', 'fd', 'sd']);
});

test('a pair that is markup is written as text', () => {
	const page = drawn({ '<s': 3 }, { 0: '<', 1: 's' });
	assert.ok(page.html(TABLE).includes('<td>&lt;s</td>'));
});

test('one pair is enough to show the figures, its rows one after the other', () => {
	const page = drawn({ as: 1 });
	assert.equal(card(page, 'ergo_bigram'), 'figures');
	assert.match(drawn({ as: 2, sa: 1 }).html(TABLE), /<\/tr><tr>/);
});

test('a key that no finger types leaves the pair out, first or second', () => {
	const layout = { 48: 'x', 0: 'a', 1: 's' };
	const page = drawn({ xa: 7, ax: 7, as: 1 }, layout);
	assert.deepEqual(firstCells(page, TABLE), ['as']);
	assert.deepEqual(shown(page, ...SHARES), ['100,0 % SHU', '100,0 %', '0,0 %']);
});

test('a page without the pair table still shows the shares', () => {
	for (const data of [{ as: 1 }, {}]) {
		const page = insightsPage({ data: { bg: counts(data) } });
		page.page.elements.delete(TABLE);
		assert.doesNotThrow(() => page.run('render_ergo_bigram_kpi()'));
	}
});

/** The same-finger card of the history and the live day, hotstring pairs spared. */
function spared({ history = {}, live = null, layout, undated = false }) {
	const page = insightsPage({ live, apps: ['a'] });
	page.state.historical_cache = { bg: history };
	if (layout) page.context.keycode_layout = layout;
	if (undated) page.page.elements.delete('date_start');
	page.run('render_sfb_kpi()');
	return page;
}

test('a pair spared by a hotstring is read like a pair typed by hand', () => {
	// « d », the space and the final sigma share a finger, the other sigma does not.
	const layout = { 2: 'd', 14: ' ', 32: 'k', 34: 'σ', 38: 'ς' };
	const entries = { 'd ': { c: 4, hs: 1 }, kΣ: { c: 2, hs: 2 } };
	for (const source of [{ history: entries }, { live: { a: { bg: entries } } }]) {
		const page = spared({ ...source, layout });
		assert.equal(page.text('sfb_avoided').split(' ')[0], '3', source.history ? 'history' : 'today');
	}
});

test('a page without a first day still spares the pairs of today', () => {
	const live = { a: { bg: { de: { c: 2, hs: 2 } } } };
	const page = spared({ live, undated: true });
	assert.equal(page.text('sfb_avoided').split(' ')[0], '2');
});
