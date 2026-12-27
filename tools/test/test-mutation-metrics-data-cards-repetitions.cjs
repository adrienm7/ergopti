// tools/test/test-mutation-metrics-data-cards-repetitions.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Repetitions Card
 * DESCRIPTION:
 * Feeds bigrams to the real page and reads the doublings card: its share, its
 * counts, its table, the sort of each column and the empty state.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	TODAY,
	typingPage,
	item,
	runner,
	heads: tableHeads
} = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const BIGRAMS = {
	aa: item(10, { hs: 4, llm: 2, o: 1 }),
	ll: item(30, { hs: 1 }),
	ee: item(20),
	ab: item(40),
	abb: item(100)
};

function shown(bigrams = BIGRAMS, { hs = true, llm = true, missing = [] } = {}) {
	const page = typingPage();
	page.toggle('btn_toggle_hs', hs);
	page.toggle('btn_toggle_llm', llm);
	for (const id of missing) page.page.elements.delete(id);
	page.publish(
		{ '2026-09-02': { a: { chars: 1 } } },
		{ historical: { bg: bigrams }, today: {}, today_date: TODAY }
	);
	return page;
}

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const first = (page) => page.rows('rep_doublings_container').map((row) => row[0]);
const heads = (page) => tableHeads(page, 'rep_doublings_container');
const click = (page, column) => page.run(heads(page)[column].click);

test('the card gives the share of doublings, their number and those made by the star', () => {
	const page = shown();
	// 60 doublings among 200 bigrams of any length; 5 of them written by a hotstring.
	assert.equal(page.text('rep_val'), '30 %');
	assert.ok(page.html('rep_val').includes('<span class="stat-unit">%</span>'));
	assert.ok(page.html('rep_val').includes(t(page, 'tooltip_rep_pct')));
	assert.equal(page.text('rep_pct'), `60 ${t(page, 'rep_doublings')}`);
	assert.equal(page.text('rep_hs_pct'), '8,3 %');
	assert.equal(page.text('rep_hs_raw'), '(5)');
	assert.equal(page.element('rep_loading').style.display, 'none');
	assert.equal(page.element('rep_details').style.display, 'flex');
});

test('the table splits each doubling into typed by hand and by the star', () => {
	const page = shown();
	assert.deepEqual(page.rows('rep_doublings_container'), [
		['l l', '30', '29', '1'],
		['e e', '20', '20', '—'],
		['a a', '10', '3', '4']
	]);
});

test('without hotstring text no doubling is credited to the star', () => {
	const page = shown(BIGRAMS, { hs: false });
	assert.equal(page.text('rep_hs_pct'), '0,0 %');
	assert.equal(page.text('rep_hs_raw'), '(0)');
	assert.deepEqual(page.rows('rep_doublings_container')[2], ['a a', '6', '3', '—']);
});

test('text written by the assistant is not counted as typed by hand', () => {
	const page = shown({ aa: item(10, { llm: 7 }) }, { llm: false });
	assert.deepEqual(page.rows('rep_doublings_container'), [['a a', '3', '3', '—']]);
});

test('an entry without counters weighs nothing and never gives a negative count', () => {
	const page = shown();
	page.state.data.bg = { aa: {}, bb: { count: 2, synth_llm: 5 } };
	page.context.render_repetitions_kpi();
	assert.deepEqual(page.rows('rep_doublings_container'), [
		['b b', '2', '0', '—'],
		['a a', '0', '0', '—']
	]);
	assert.equal(page.text('rep_val'), '100 %');
});

test('large figures are grouped as the interface language writes them', () => {
	const page = shown({ aa: item(2000, { hs: 1500 }) });
	assert.deepEqual(page.rows('rep_doublings_container'), [['a a', '2 000', '500', '1 500']]);
	assert.equal(page.text('rep_pct'), `2 000 ${t(page, 'rep_doublings')}`);
	assert.equal(page.text('rep_hs_raw'), '( 1 500 )');
});

test('without any bigram the card shows a dash and the table says so', () => {
	const page = shown({});
	assert.equal(page.text('rep_val'), '—');
	assert.equal(page.text('rep_pct'), `0 ${t(page, 'rep_doublings')}`);
	assert.equal(page.text('rep_hs_pct'), '0,0 %');
	assert.deepEqual(page.rows('rep_doublings_container'), [[t(page, 'rep_no_data')]]);
	assert.match(page.html('rep_doublings_container'), /<td colspan="4" class="table-none">/);
});

test('a share is rounded to one decimal, and a single pair is already a share', () => {
	const third = shown({ aa: item(1, { hs: 1 }), ab: item(2) });
	assert.equal(third.text('rep_val'), '33,3 %');
	assert.equal(third.text('rep_hs_pct'), '100,0 %');
	const alone = shown({ aa: item(1) });
	assert.equal(alone.text('rep_val'), '100 %');
});

test('the titles are those of the language, numbers aligned at the end, the largest first', () => {
	const page = shown();
	const columns = heads(page);
	assert.deepEqual(
		columns.map((head) => [head.title, head.align, head.sort]),
		[
			[`${t(page, 'rep_table_bigram')} ↕`, 'start', undefined],
			[`${t(page, 'rep_table_total')} ↓`, 'end', 'descending'],
			[`${t(page, 'rep_table_manual')} ↕`, 'end', undefined],
			[`${t(page, 'rep_table_via_star')} ↕`, 'end', undefined]
		]
	);
});

test('each title sorts its column, a second press reverses it', () => {
	const page = shown();
	click(page, 1);
	assert.deepEqual(first(page), ['a a', 'e e', 'l l']);
	assert.equal(heads(page)[1].sort, 'ascending');
	assert.match(heads(page)[1].title, /↑$/);
	click(page, 1);
	assert.deepEqual(first(page), ['l l', 'e e', 'a a']);
	click(page, 0);
	assert.deepEqual(first(page), ['a a', 'e e', 'l l'], 'letters start from the first');
	assert.equal(heads(page)[0].sort, 'ascending');
	assert.equal(heads(page)[1].sort, undefined);
	click(page, 0);
	assert.deepEqual(first(page), ['l l', 'e e', 'a a']);
	click(page, 2);
	assert.deepEqual(first(page), ['l l', 'e e', 'a a'], 'numbers start from the largest');
	click(page, 3);
	assert.deepEqual(first(page), ['a a', 'l l', 'e e']);
	click(page, 3);
	assert.deepEqual(first(page), ['e e', 'l l', 'a a']);
});

test('a page without the table or a figure still draws the rest', () => {
	for (const id of [
		'rep_doublings_container',
		'rep_loading',
		'rep_details',
		'rep_val',
		'rep_pct',
		'rep_hs_pct',
		'rep_hs_raw'
	]) {
		const page = shown(BIGRAMS, { missing: [id] });
		const other = id === 'rep_pct' ? 'rep_hs_raw' : 'rep_pct';
		assert.ok(page.text(other).includes(id === 'rep_pct' ? '5' : '60'), id);
	}
});

test('the table holds its titles and rows with nothing between them', () => {
	const html = shown().html('rep_doublings_container');
	const between = (part, tag) =>
		new RegExp(`<${part}>([\\s\\S]*?)</${part}>`)
			.exec(html)[1]
			.replace(new RegExp(`<${tag}[ >][\\s\\S]*?</${tag}>`, 'g'), '')
			.trim();
	assert.equal(between('thead', 'tr'), '');
	assert.equal(between('tr', 'th'), '');
	assert.equal(between('tbody', 'tr'), '');
});

report('typing metrics repetitions card');
