// tools/test/test-mutation-metrics-data-insights-trigrams.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Ergonomic Trigram Card
 * DESCRIPTION:
 * Draws the trigram card of the real page on a QWERTY layout and reads the
 * shares of redirections and skipgrams and their sorted table.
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

const TABLE = 'ergo_trigram_table_container';
const SHARES = ['ergo_sfs_pct', 'ergo_sks_pct', 'ergo_redir_pct', 'ergo_bad_redir_pct'];

const counts = (entries) =>
	Object.fromEntries(Object.entries(entries).map(([key, count]) => [key, { count }]));

function drawn(entries, layout) {
	const page = insightsPage({ data: { tg: counts(entries) } });
	if (layout) page.context.keycode_layout = layout;
	page.run('render_ergo_trigram_kpi()');
	return page;
}

/** The four shares of one sequence: skipgram, same key, redirection, bad one. */
const families = (sequence, layout) =>
	shown(drawn({ [sequence]: 1 }, layout), ...SHARES).map((share) => share === '100,00 %');

test('each family is recognized from the fingers of the three keys', () => {
	for (const [sequence, expected] of [
		// Same finger first and last, another in between; hands alternate.
		['fjr', [true, false, false, false]],
		// The same key around another one.
		['aja', [false, true, false, false]],
		// Ring, pinky, ring on one hand: a redirection with no index finger.
		['sas', [false, true, true, true]],
		// Pinky, mid, ring: a peak, and pinky, ring would be a roll.
		['ads', [false, false, true, true]],
		['das', [false, false, true, true]],
		// The index finger in any place spares the « bad » redirection.
		['fas', [false, false, true, false]],
		['afs', [false, false, true, false]],
		['asf', [false, false, false, false]],
		['sfa', [false, false, true, false]],
		['asd', [false, false, false, false]],
		// Mid then index then pinky: the peak needs those two ranks apart.
		['dfa', [false, false, true, false]],
		['dsa', [false, false, false, false]],
		// A repeated finger is no redirection and no skipgram.
		['aaa', [false, false, false, false]],
		['ssa', [false, false, false, false]],
		['ass', [false, false, false, false]],
		// Two hands: no redirection.
		['ajs', [false, false, false, false]],
		['jas', [false, false, false, false]],
		['asj', [false, false, false, false]]
	])
		assert.deepEqual(families(sequence), expected, sequence);
});

test('a sequence with a thumb or an unmapped character is not counted', () => {
	const layout = { 0: 'a', 1: 's', 2: 'd', 49: ' ' };
	for (const sequence of [' as', 'a s', 'as ', '9as', 'a9s', 'as9', 'as', 'asds']) {
		const page = drawn({ [sequence]: 5 }, layout);
		assert.equal(card(page, 'ergo_trigram'), label(page, 'no_data'), sequence);
		assert.equal(page.html(TABLE), '', sequence);
	}
	assert.equal(card(drawn({ ASD: 1 }), 'ergo_trigram'), 'figures');
});

test('the headline is the redirection share of all counted sequences', () => {
	const page = drawn({ ads: 1, asd: 2, asf: 1, sad: 0, das: -3, sda: undefined });
	assert.equal(page.text('ergo_trigram_val'), `25,00 % ${label(page, 'lbl_redir')}`);
	assert.deepEqual(shown(page, ...SHARES), ['0,00 %', '0,00 %', '25,00 %', '25,00 %']);
	assert.deepEqual(page.rows(TABLE), [
		['ads', '1', label(page, 'lbl_bad_redir')],
		['ads', '1', label(page, 'lbl_redir')]
	]);
	assert.match(page.html(TABLE), /<\/tr><tr>/);
});

test('with nothing to count the card says so', () => {
	const page = drawn({});
	assert.equal(card(page, 'ergo_trigram'), label(page, 'no_data'));
	assert.deepEqual(shown(page, ...SHARES), ['0,00 %', '0,00 %', '0,00 %', '0,00 %']);
});

test('each family lists its most typed sequences only', () => {
	// Typed rarest first, so that only the sort picks the ones kept.
	for (const [kind, kept, sequences] of [
		['SFS', 8, ['fjr', 'fjt', 'fjg', 'fjv', 'fjc', 'fjb', 'rjf', 'rjg', 'rjv']],
		['SKS', 6, ['aja', 'sjs', 'djd', 'fjf', 'gjg', 'rjr', 'eje']],
		['lbl_redir', 6, ['ads', 'das', 'fas', 'afs', 'sfa', 'qes', 'qew']],
		['lbl_bad_redir', 8, ['ads', 'das', 'sas', 'dad', 'ada', 'qew', 'wqw', 'sds', 'qeq']]
	]) {
		const typed = sequences.map((sequence, rank) => [sequence, 100 - rank]).reverse();
		const page = drawn(Object.fromEntries(typed));
		const name = kind.startsWith('lbl_') ? label(page, kind) : kind;
		assert.deepEqual(
			page
				.rows(TABLE)
				.filter((row) => row[2] === name)
				.map((row) => row[0]),
			sequences.slice(0, kept),
			kind
		);
	}
});

test('the table sorts by count, sequence or kind, and reverses on a second click', () => {
	const page = drawn({ sjs: 5, aja: 9, fjr: 7 });
	const sort = (column) => {
		page.context.sort_ergo_trigram_table(column);
		return firstCells(page, TABLE);
	};
	const announced = () => head(page, TABLE).map((cell) => cell.order);
	assert.deepEqual(firstCells(page, TABLE), ['aja', 'fjr', 'sjs']);
	assert.deepEqual(announced(), [null, 'descending', null]);
	assert.deepEqual(
		head(page, TABLE).map((cell) => [cell.title, cell.align, cell.action]),
		[
			[`${label(page, 'tab_trigrams')} ↕`, 'start', "sort_ergo_trigram_table('seq')"],
			[`${label(page, 'errors_table_occ')} ↓`, 'end', "sort_ergo_trigram_table('count')"],
			[`${label(page, 'col_kind')} ↕`, 'center', "sort_ergo_trigram_table('kind')"]
		]
	);
	assert.deepEqual(sort('count'), ['sjs', 'fjr', 'aja']);
	assert.deepEqual(announced(), [null, 'ascending', null]);
	assert.deepEqual(sort('seq'), ['aja', 'fjr', 'sjs']);
	assert.deepEqual(announced(), ['ascending', null, null]);
	assert.deepEqual(sort('seq'), ['sjs', 'fjr', 'aja']);
	// « SFS » comes before « SKS »: « fjr » is the only skipgram of the first.
	assert.equal(sort('kind')[0], 'fjr');
	assert.deepEqual(announced(), [null, null, 'ascending']);
	assert.equal(sort('kind')[2], 'fjr');
	assert.deepEqual(sort('count'), ['aja', 'fjr', 'sjs']);
});

test('a sequence that is markup is written as text', () => {
	const page = drawn({ '<j<': 3 }, { 0: '<', 38: 'j' });
	assert.ok(page.html(TABLE).includes('<td>&lt;j&lt;</td>'));
});

test('a key that no finger types leaves the sequence out, wherever it stands', () => {
	const layout = { 48: 'x', 0: 'a', 1: 's', 2: 'd' };
	const page = drawn({ xas: 7, axs: 7, asx: 7, asd: 1 }, layout);
	assert.equal(page.text('ergo_redir_pct'), '0,00 %');
	assert.equal(card(page, 'ergo_trigram'), 'figures');
});

test('a page without the sequence table still shows the shares', () => {
	for (const data of [{ ads: 1 }, {}]) {
		const page = insightsPage({ data: { tg: counts(data) } });
		page.page.elements.delete(TABLE);
		assert.doesNotThrow(() => page.run('render_ergo_trigram_kpi()'));
	}
});
