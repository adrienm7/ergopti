// tools/test/test-mutation-metrics-data-insights-apps.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Applications Card
 * DESCRIPTION:
 * Draws the per-application card of the real page and reads the fastest and most
 * typed applications, the switched pair, layouts, held keys and sorted table.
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
	label,
	words
} = require('./support/metrics-data-insights-page.cjs');

const TABLE = 'apps_table_container';
const HEADLINES = ['apps_val', 'apps_fastest', 'apps_top_volume', 'apps_top_pair'];

function drawn(...days) {
	const page = insightsPage({
		days: Object.fromEntries(days.map((day, i) => [`2026-09-0${i + 1}`, day]))
	});
	page.run('render_apps_kpi()');
	return page;
}

/** One application typing a number of characters in a number of seconds. */
const app = (chars, seconds, extra = {}) => ({ chars, time: seconds * 1000, ...extra });

const active = (page, n) => `${n} ${label(page, 'unit_active_apps')}`;

test('days add up per application and only typed ones are listed', () => {
	const page = drawn(
		{ code: app(300, 60), mail: app(400, 200), idle: app(0, 10) },
		{ code: app(200, 40) }
	);
	const chars = label(page, 'col_chars');
	assert.deepEqual(shown(page, ...HEADLINES), [
		active(page, 2),
		`code (300 ${label(page, 'unit_cpm')})`,
		`code (500 ${chars})`,
		'—'
	]);
	assert.deepEqual(page.rows(TABLE), [
		['code', '500', '300', '1 min 40 s'],
		['mail', '400', '120', '3 min 20 s']
	]);
	assert.equal(card(page, 'apps'), 'figures');
});

test('the fastest application needs two hundred characters', () => {
	const page = drawn({ fluke: app(199, 1), big: app(900, 600), slow: app(200, 120) });
	assert.equal(page.text('apps_fastest'), `slow (100 ${label(page, 'unit_cpm')})`);
	assert.equal(drawn({ a: app(5, 1) }).text('apps_fastest'), '—');
});

test('the most typed application is named wherever it was first seen', () => {
	const page = drawn({ a: app(10, 1), b: app(30, 1), c: app(20, 1) });
	assert.ok(page.text('apps_top_volume').startsWith('b (30 '));
});

test('switching back and forth counts as one pair', () => {
	const page = drawn(
		{
			web: app(10, 1, { switches_to: { code: 3, mail: 5 } }),
			code: app(10, 1, { switches_to: { web: 4 } })
		},
		{ web: app(10, 1, { switches_to: { code: 1, mail: 0 } }) }
	);
	assert.equal(page.text('apps_top_pair'), 'code ↔ web (8×)');
});

test('the three most used layouts are named, the others counted', () => {
	const layouts = (seen) => drawn({ a: app(1, 1, { layouts_seen: seen }) }).text('apps_layouts');
	assert.equal(layouts({ azerty: 2, bepo: 9, ergo: 5 }), 'bepo (9×), ergo (5×), azerty (2×)');
	assert.equal(layouts({ a: 1, b: 4, c: 3, d: 2, e: 5 }), 'e (5×), b (4×), c (3×) +2');
	assert.equal(layouts({}), '—');
	const twice = drawn(
		{ a: app(1, 1, { layouts_seen: { bepo: 2 } }) },
		{ a: app(1, 1, { layouts_seen: { bepo: 3 } }) }
	);
	assert.equal(twice.text('apps_layouts'), 'bepo (5×)');
});

test('the held key is the one with the longest mean over five presses', () => {
	const held = (hold) => drawn({ a: app(1, 1, { kc_hold: hold }) }).text('apps_top_mod_hold');
	assert.equal(
		held({ 56: { s: 1000, n: 5, m: 450 }, 59: { s: 900, n: 10, m: 800 }, 55: { s: 9000, n: 4 } }),
		'shift 200 ms (max 450)'
	);
	assert.equal(held({ 999: { s: 61, n: 6, m: 20 } }), 'kc999 10 ms (max 20)');
	assert.equal(held({ 56: { s: 5000, n: 4, m: 1 } }), '—');
	assert.equal(held({ 56: {} }), '—');
	const twoDays = drawn(
		{ a: app(1, 1, { kc_hold: { 56: { s: 300, n: 3, m: 200 } } }) },
		{ a: app(1, 1, { kc_hold: { 56: { s: 500, n: 2, m: 120 } } }) }
	);
	assert.equal(twoDays.text('apps_top_mod_hold'), 'shift 160 ms (max 200)');
});

test('the table keeps twelve applications and draws each bar against the first', () => {
	const many = {};
	for (let n = 1; n <= 14; n++) many[`app${n}`] = app(n * 100, 60);
	const page = drawn(many);
	const names = firstCells(page, TABLE);
	assert.equal(names.length, 12);
	assert.deepEqual([names[0], names[11]], ['app14', 'app3']);
	const bars = [...page.html(TABLE).matchAll(/width:(\d+)%;background:([^"]*)"/g)];
	assert.deepEqual([bars[0][1], bars[11][1], bars[0][2]], ['100', '21', 'var(--subject-mark)']);
	assert.match(page.html(TABLE), /<\/tr><tr>/);
});

test('an application with no measured time has no speed', () => {
	const page = drawn({ a: { chars: 3 }, b: app(1, 0.001) });
	assert.deepEqual(page.rows(TABLE), [
		['a', '3', '—', '0 ms'],
		['b', '1', '60 000', '1 ms']
	]);
});

test('each column sorts the table and a second click reverses it', () => {
	const page = drawn({ bb: app(300, 30), aa: app(100, 120), cc: app(200, 60) });
	const sort = (column) => {
		page.context.sort_apps_table(column);
		return firstCells(page, TABLE);
	};
	const announced = () => head(page, TABLE).map((cell) => cell.order);
	assert.deepEqual(firstCells(page, TABLE), ['bb', 'cc', 'aa']);
	assert.deepEqual(announced(), [null, 'descending', null, null]);
	assert.deepEqual(
		head(page, TABLE).map((cell) => [cell.title, cell.align, cell.action]),
		[
			[`${label(page, 'col_app')} ↕`, 'start', "sort_apps_table('name')"],
			[`${label(page, 'col_chars')} ↓`, 'start', "sort_apps_table('chars')"],
			[`${label(page, 'unit_cpm')} ↕`, 'end', "sort_apps_table('cpm')"],
			[`${label(page, 'col_active_time')} ↕`, 'end', "sort_apps_table('time_ms')"]
		]
	);
	assert.deepEqual(sort('chars'), ['aa', 'cc', 'bb']);
	assert.deepEqual(announced(), [null, 'ascending', null, null]);
	assert.deepEqual(sort('name'), ['aa', 'bb', 'cc']);
	assert.deepEqual(announced(), ['ascending', null, null, null]);
	assert.deepEqual(sort('name'), ['cc', 'bb', 'aa']);
	assert.deepEqual(sort('time_ms'), ['aa', 'cc', 'bb']);
	assert.deepEqual(announced(), [null, null, null, 'descending']);
	assert.deepEqual(sort('time_ms'), ['bb', 'cc', 'aa']);
});

test('with nothing typed the card counts no application and keeps no table', () => {
	const page = drawn({ a: app(5, 1) });
	page.context.metrics_manifest = {};
	page.run('render_apps_kpi()');
	assert.equal(page.text('apps_val'), active(page, 0));
	assert.equal(card(page, 'apps'), label(page, 'no_data'));
	assert.equal(page.html(TABLE), '');
});

test('names that are markup are written as text', () => {
	const page = drawn({
		'<a>': app(200, 1, {
			switches_to: { '<b>': 1 },
			layouts_seen: { '<c>': 1 }
		})
	});
	for (const id of ['apps_fastest', 'apps_top_volume', 'apps_top_pair', 'apps_layouts'])
		assert.ok(!/<[abc]>/.test(page.html(id)), id);
	assert.equal(words(page.html(TABLE)).includes('&lt;a&gt;'), true);
});

test('the most frequent pair is named, whichever was seen first', () => {
	const page = drawn({
		a: app(1, 1, { switches_to: { b: 1 } }),
		c: app(1, 1, { switches_to: { d: 9 } })
	});
	assert.equal(page.text('apps_top_pair'), 'c ↔ d (9×)');
});

test('counts the host left at zero stay at zero', () => {
	const page = drawn({
		a: app(1, 60, { switches_to: { b: 0 }, layouts_seen: { bepo: 0 } })
	});
	assert.deepEqual(shown(page, 'apps_top_pair', 'apps_layouts'), ['a ↔ b (0×)', 'bepo (0×)']);
});

test('a fourth layout is counted apart', () => {
	const page = drawn({ a: app(1, 1, { layouts_seen: { a: 4, b: 3, c: 2, d: 1 } }) });
	assert.ok(page.text('apps_layouts').endsWith('c (2×) +1'));
});

test('a held key is read even below a millisecond, the first of two equals', () => {
	const held = (hold) => drawn({ a: app(1, 1, { kc_hold: hold }) }).text('apps_top_mod_hold');
	assert.equal(held({ 56: { s: 2, n: 5 } }), 'shift 0 ms (max 0)');
	assert.equal(held({ 56: { n: 5 } }), '—');
	assert.equal(
		held({ 56: { s: 50, n: 5, m: 1 }, 59: { s: 50, n: 5, m: 2 } }),
		'shift 10 ms (max 1)'
	);
});

test('a single character at one a minute has a full bar and a speed', () => {
	const page = drawn({ a: app(1, 60) });
	assert.deepEqual(page.rows(TABLE)[0].slice(1, 3), ['1', '1']);
	assert.ok(page.html(TABLE).includes('width:100%;background:'));
});

test('sorting before anything was typed draws no table', () => {
	const page = insightsPage({});
	page.context.sort_apps_table('name');
	assert.equal(page.html(TABLE), '');
});

test('a day without a press count adds none to the held key', () => {
	const page = drawn(
		{ a: app(1, 1, { kc_hold: { 56: { s: 400, n: 4 } } }) },
		{ a: app(1, 1, { kc_hold: { 56: { s: 100 } } }) }
	);
	assert.equal(page.text('apps_top_mod_hold'), '—');
});
