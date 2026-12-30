// tools/test/test-mutation-metrics-data-insights-errors.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Errors Card
 * DESCRIPTION:
 * Draws the errors card of the real page and reads the overall rate, the worst
 * pair, the correction cascades and the sorted table of the pairs corrected.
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

const TABLE = 'errors_bigrams_container';
const FIGURES = ['errors_val', 'errors_total', 'errors_worst'];
const APPS = ['errors_cascades', 'errors_recovery'];

/** Pairs given as [occurrences, corrections]. */
const typed = (entries) =>
	Object.fromEntries(
		Object.entries(entries).map(([pair, [count, errors]]) => [pair, { count, errors }])
	);

function drawn(entries, figures = {}) {
	const page = insightsPage({ data: { bg: typed(entries) }, ...figures });
	page.run('render_errors_kpi()');
	return page;
}

test('the rate counts every pair, the table those corrected often enough', () => {
	const page = drawn({ er: [5, 1], es: [4, 4], le: [91, 0], 'a ': [100, 5] });
	assert.equal(page.text('errors_val'), `5,00 ${label(page, 'unit_global_rate')}`);
	assert.deepEqual(shown(page, 'errors_total', 'errors_worst'), ['10', 'er (20,0 %)']);
	assert.deepEqual(page.rows(TABLE), [
		['er', '5', '1', '20,0 %'],
		['a', '100', '5', '5,0 %']
	]);
	assert.equal(card(page, 'errors'), 'figures');
});

test('a marker after a character, a longer key or an unused pair is no correction', () => {
	const page = drawn({
		'a\n': [10, 10],
		'a[': [10, 10],
		abc: [10, 10],
		a: [10, 10],
		ab: [0, 7],
		cd: [-4, 7],
		ef: [undefined, 7],
		gh: [10, undefined]
	});
	assert.deepEqual(shown(page, 'errors_total', 'errors_worst'), ['0', '—']);
	assert.equal(page.text('errors_val'), `0,00 ${label(page, 'unit_global_rate')}`);
	assert.ok(page.html(TABLE).includes(label(page, 'errors_no_data')));
	assert.equal(card(page, 'errors'), label(page, 'no_data'));
});

test('one corrected rare pair shows the card with no table row', () => {
	const page = drawn({ x: [1, 1], ab: [1, 1] });
	assert.equal(card(page, 'errors'), 'figures');
	assert.equal(page.text('errors_val'), `100,00 ${label(page, 'unit_global_rate')}`);
	assert.equal(page.text('errors_worst'), '—');
});

test('cascades and recovery add up the selected applications', () => {
	const days = {
		'2026-09-01': {
			code: {
				cascade_count_total: 2,
				cascade_max_len: 3,
				recovery_time_sum_ms: 900,
				recovery_time_count: 3
			},
			mail: { cascade_count_total: 1, cascade_max_len: 7 }
		},
		'2026-09-02': {
			code: { cascade_count_total: 4, cascade_max_len: 5, recovery_time_sum_ms: 700 },
			web: { recovery_time_count: 1 },
			idle: {}
		}
	};
	assert.deepEqual(shown(drawn({}, { days }), ...APPS), ['7 (max 7 BS)', '400 ms (× 4)']);
	assert.deepEqual(shown(drawn({}), ...APPS), ['—', '—']);
	const one = { '2026-09-01': { a: { cascade_count_total: 1, cascade_max_len: 1 } } };
	assert.deepEqual(shown(drawn({}, { days: one }), ...APPS), ['1 (max 1 BS)', '—']);
	const once = { '2026-09-01': { a: { recovery_time_count: 1, recovery_time_sum_ms: 1 } } };
	assert.equal(drawn({}, { days: once }).text('errors_recovery'), '1 ms (× 1)');
});

test('the worst pair is the most often corrected in proportion', () => {
	const page = drawn({ aa: [10, 1], bb: [10, 9], cc: [1000, 90] });
	assert.equal(page.text('errors_worst'), 'bb (90,0 %)');
});

test('the table shows the twenty worst pairs of the sorted column', () => {
	const entries = {};
	for (let n = 0; n < 22; n++) entries[`a${String.fromCharCode(65 + n)}`] = [100, n + 1];
	const page = drawn(entries);
	const pairs = firstCells(page, TABLE);
	assert.equal(pairs.length, 20);
	assert.deepEqual([pairs[0], pairs[19]], ['aV', 'aC']);
	assert.match(page.html(TABLE), /<\/tr><tr>/);
});

test('each column sorts the table and a second click reverses it', () => {
	const page = drawn({ bb: [30, 3], aa: [10, 2], cc: [20, 1] });
	const sort = (column) => {
		page.context.sort_errors_table(column);
		return firstCells(page, TABLE);
	};
	const announced = () => head(page, TABLE).map((cell) => cell.order);
	assert.deepEqual(firstCells(page, TABLE), ['aa', 'bb', 'cc']);
	assert.deepEqual(announced(), [null, null, null, 'descending']);
	assert.deepEqual(
		head(page, TABLE).map((cell) => [cell.title, cell.align, cell.action]),
		[
			[`${label(page, 'errors_table_bigram')} ↕`, 'start', "sort_errors_table('pair')"],
			[`${label(page, 'errors_table_occ')} ↕`, 'end', "sort_errors_table('count')"],
			[`${label(page, 'errors_table_errors')} ↕`, 'end', "sort_errors_table('errors')"],
			[`${label(page, 'errors_table_rate')} ↓`, 'end', "sort_errors_table('rate')"]
		]
	);
	assert.deepEqual(sort('rate'), ['cc', 'bb', 'aa']);
	assert.deepEqual(announced(), [null, null, null, 'ascending']);
	assert.deepEqual(sort('pair'), ['aa', 'bb', 'cc']);
	assert.deepEqual(announced(), ['ascending', null, null, null]);
	assert.deepEqual(sort('pair'), ['cc', 'bb', 'aa']);
	assert.deepEqual(sort('count'), ['bb', 'cc', 'aa']);
	assert.deepEqual(announced(), [null, 'descending', null, null]);
	assert.deepEqual(sort('errors'), ['bb', 'aa', 'cc']);
	assert.deepEqual(sort('errors'), ['cc', 'aa', 'bb']);
});

test('a corrected pair that is markup is written as text', () => {
	const page = drawn({ '<a': [5, 5] });
	assert.ok(page.html(TABLE).includes('<td>&lt;a</td>'));
	assert.ok(page.html('errors_worst').startsWith('&lt;a'));
});

test('every figure of an empty card reads as zero or a dash', () => {
	const page = drawn({});
	const rate = `0,00 ${label(page, 'unit_global_rate')}`;
	assert.deepEqual(shown(page, ...FIGURES), [rate, '0', '—']);
});

test('a cascade of unknown length is written as zero', () => {
	const days = {
		'2026-09-01': { a: { cascade_count_total: 1 }, b: {} }
	};
	assert.equal(drawn({}, { days }).text('errors_cascades'), '1 (max 0 BS)');
});

test('a page without the pair table still shows the figures', () => {
	for (const entries of [{ ab: [5, 1] }, {}]) {
		const page = insightsPage({ data: { bg: typed(entries) } });
		page.page.elements.delete(TABLE);
		assert.doesNotThrow(() => page.run('render_errors_kpi()'));
	}
});
