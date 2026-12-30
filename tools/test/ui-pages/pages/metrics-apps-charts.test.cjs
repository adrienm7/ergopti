// tools/test/ui-pages/pages/metrics-apps-charts.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Drawings Test
 * DESCRIPTION:
 * What the screen-time window draws from a projection: the days, the two maps
 * and their choice of what to count, the tables and the two periods compared.
 *
 * ROOT CAUSE ENCODED:
 * A projection may lack anything: no key typed, no passage, a title without a
 * count. The drawing then says so; it never writes « NaN » nor stays as it was.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage, recordCharts } = require('../../support/metrics-apps-page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-charts');
const plain = (value) => JSON.parse(JSON.stringify(value));
const HOUR = 3600000;

/** The real page, with the empty places of the drawings asked for. */
function open(...ids) {
	const { context, elements, posts } = loadMetricsAppsPage();
	const add = (id) => {
		elements.set(id, context.document.createElement('div'));
		return elements.get(id);
	};
	ids.forEach(add);
	const evaluate = (code) => vm.runInContext(code, context);
	/** The markup of a place, its unbreakable spaces read as spaces. */
	const html = (id) => elements.get(id).innerHTML.replace(/[\u00a0\u202f]/g, ' ');
	const words = (key) => context._i18n_strings[key];
	/** The text of each cell of a table, row by row. */
	const cells = (id) =>
		[...html(id).matchAll(/<tr>(.*?)<\/tr>/gs)].map(([, row]) =>
			[...row.matchAll(/<td[^>]*>(.*?)<\/td>/gs)].map(([, cell]) => cell)
		);
	return { context, elements, posts, evaluate, html, words, cells };
}

/** A day of the projection. */
const dayOf = (more = {}) => ({
	chars: 100,
	time_ms: HOUR,
	active_ms: HOUR / 4,
	first_min: 60,
	last_min: 120,
	...more
});
const byDate = (days) => ({ rich: { by_date: days } });

test('the days give their text, their share of typing and their first and last keys', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	context.renderDailyTrajectories(
		byDate({
			'2026-03-02': dayOf(),
			'2026-03-01': dayOf({ chars: 0, time_ms: 0, active_ms: 0, first_min: null, last_min: null })
		})
	);
	const values = (id) => plain(drawn[id].points).map(({ value }) => value);
	assert.deepEqual(values('daily_trio_chart'), [0, 100]);
	assert.deepEqual(values('daily_active_ratio_chart'), [0, 25], 'a day without a screen is 0 %');
	const bounds = drawn.daily_bounds_chart;
	assert.deepEqual(
		plain(bounds.points).map((point) => point.values),
		[[60, 120]],
		'a day without a key has no first key'
	);
	assert.deepEqual(plain(bounds.bounds), [0, 24 * 60]);
	assert.deepEqual(plain(bounds.ticks), [0, 360, 720, 1080, 1440]);
});

test('days without a key say so, and one day alone hides these cards', () => {
	const { context, html, words } = open('daily_bounds_chart');
	recordCharts(context);
	const cards = [{ hidden: null }];
	context.document.querySelectorAll = (selector) => (selector === '.by-day' ? cards : []);
	const quiet = dayOf({ first_min: null });
	context.renderDailyTrajectories(byDate({ '2026-03-01': quiet, '2026-03-02': quiet }));
	assert.ok(html('daily_bounds_chart').includes(words('ui_apps.kpi_no_keystrokes')));
	assert.equal(cards[0].hidden, false);
	context.renderDailyTrajectories(byDate({ '2026-03-01': quiet }));
	assert.equal(cards[0].hidden, true);
});

test('a map counts the text or the time, as its two buttons say', () => {
	const { context, evaluate, html } = open(
		'activity_calendar_container',
		'hour_weekday_heatmap_container'
	);
	const today = evaluate('formatMetricsDateKey(metricsLocalDayOrdinal(new Date()))');
	context.__manifest = {
		[today]: {
			Mail: { chars: 12, time_ms: 2 * HOUR },
			Idle: {},
			_sys: { chars: 500, time_ms: HOUR },
			_system: { chars: 500 }
		},
		'2020-01-01': null
	};
	evaluate('manifestData = __manifest');
	const calls = [];
	context.screenTimeOf = (app) => app.time_ms || 0;
	const { draw_calendar: calendar, draw_week_hours: week } = context;
	context.draw_calendar = (days, words) => (calls.push(plain(days)), calendar(days, words));
	context.draw_week_hours = (matrix, words) => (calls.push(plain(matrix)), week(matrix, words));
	context._lastAggData = {
		rich: {
			hour_weekday: { '09|0': { chars: 7, time_ms: HOUR }, '10|6': { chars: 0, time_ms: 0 } }
		}
	};
	const focused = [];
	context.document.querySelector = (selector) => {
		focused.push(selector);
		return selector.startsWith('#activity') ? { focus: () => focused.push('focus') } : null;
	};
	const pressed = (id) => [...html(id).matchAll(/aria-pressed="(\w+)"/g)].map(([, on]) => on);

	context.setMapMode('calendar', 'time');
	assert.deepEqual(calls.pop(), { [today]: 2 * HOUR });
	assert.deepEqual(pressed('activity_calendar_container'), ['true', 'false']);
	context.setMapMode('calendar', 'anything else');
	assert.deepEqual(calls.pop(), { [today]: 12 });
	assert.deepEqual(pressed('activity_calendar_container'), ['false', 'true']);
	context.setMapMode('week', 'time');
	const hours = calls.pop();
	assert.deepEqual([hours[0][9], hours[6][10], hours[1][9]], [HOUR, 0, 0]);
	context.setMapMode('week', 'chars');
	assert.equal(calls.pop()[0][9], 7);
	assert.deepEqual(focused, [
		'#activity_calendar_container [aria-pressed="true"]',
		'focus',
		'#activity_calendar_container [aria-pressed="true"]',
		'focus',
		'#hour_weekday_heatmap_container [aria-pressed="true"]',
		'#hour_weekday_heatmap_container [aria-pressed="true"]'
	]);
	evaluate('manifestData = null');
	context.renderActivityCalendar();
	assert.deepEqual(calls.pop(), {});
});

test('a map writes a duration, a count, or a plain zero', () => {
	const { context } = open();
	assert.equal(context.mapCount('time', 0), '0');
	assert.equal(context.mapCount('time', HOUR), context.formatDuration(HOUR));
	assert.ok(context.mapCount('chars', 3).startsWith('3 '));
});

/** A day of the ribbon, one type an hour. */
const ribbonOf = (days) => ({
	rich: {
		ribbon: Object.fromEntries(
			Array.from({ length: days }, (_, i) => [
				new Date(Date.UTC(2026, 0, 1 + i)).toJSON().slice(0, 10),
				{ '09': { Work: HOUR / 2 }, 10: { Play: HOUR } }
			])
		)
	}
});

test('the squares of the days are numbered while they are few', () => {
	const { context, html } = open('ribbon_container');
	context.renderRibbon(ribbonOf(31));
	assert.ok(html('ribbon_container').includes('1 Play · 2 Work'));
	assert.equal(html('ribbon_container').match(/text-anchor="middle">[12]</g).length, 62);
	context.renderRibbon(ribbonOf(32));
	assert.ok(!html('ribbon_container').includes('1 Play'));
	assert.equal(html('ribbon_container').match(/text-anchor="middle">[12]</g), null);
});

test('a day hour by hour leaves out a slot that is no hour', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	const rows = [
		{ app: 'Mail', hour: '09', ms: HOUR / 2 },
		{ app: 'Mail', hour: '09', ms: HOUR / 4 },
		{ app: 'Mail', hour: '42', ms: HOUR }
	];
	context.renderDayTimeline({ rich: { timeline_day: { date: '2026-03-01', rows } } });
	const { points } = drawn.day_timeline_container;
	assert.equal(points.length, 24);
	const used = plain(points).flatMap(({ values }, hour) => (values[0] > 0 ? [hour] : []));
	assert.deepEqual(used, [9]);
});

test('the parts of a chart gather what is not among the first four', () => {
	const { context, words } = open();
	const parts = context.gatherParts({ a: 9, b: 8, c: 7, d: 6, e: 5, f: 4, none: 0 });
	assert.deepEqual(plain(parts.names), ['a', 'b', 'c', 'd', words('ui_apps.others')]);
	assert.deepEqual(plain(context.partValues(parts, { a: 1, e: 2, f: 3, b: -1 })), [1, 0, 0, 0, 5]);
	assert.deepEqual(plain(context.partValues(parts, undefined)), [0, 0, 0, 0, 0]);
	assert.equal(plain(context.gatherParts({ a: 1, b: 1, c: 1, d: 1, e: 1 }).names).length, 5);
});

test('a card drawn again keeps the values a reader opened', () => {
	const { context, elements } = open('one');
	const card = elements.get('one');
	const folds = [{ open: true }, { open: false }];
	card.querySelector = () => (card.innerHTML === 'new' ? folds[1] : folds[0]);
	context.drawCard(
		'one',
		({ width, height }) => (assert.deepEqual([width, height], [600, 190]), 'new')
	);
	assert.equal(folds[1].open, true);
	card.innerHTML = '';
	card.querySelector = () => (card.innerHTML === 'empty' ? null : { open: true });
	context.drawCard('one', () => 'empty');
	assert.equal(card.innerHTML, 'empty', 'nothing to open again');
});

test('the days with the most text come first, a day without a count as zero', () => {
	const { context, cells, html, words } = open('top_days_tbody');
	context.renderTopDaysTable(
		byDate({
			'2026-03-01': { time_ms: 0 },
			'2026-03-02': dayOf({ switches: 3, sessions: 4 }),
			'2026-03-03': { time_ms: 0 }
		})
	);
	const rows = cells('top_days_tbody');
	assert.deepEqual(
		rows.map(([, chars, , switches, sessions]) => [chars, switches, sessions]),
		[
			['100', '3', '4'],
			['0', '0', '0'],
			['0', '0', '0']
		]
	);
	context.renderTopDaysTable(byDate({}));
	assert.ok(html('top_days_tbody').includes(words('ui_apps.empty_days')));
});

test('the longest sessions are read from the window when nothing is given', () => {
	const { context, cells } = open('top_sessions_tbody');
	const session = (app, ms) => ({ date: '2026-03-01', app, ms, chars: 1 });
	const rows = [session('Short', 60000), session('<Long>', HOUR)];
	context.getAggregatedData = () => ({ rich: { sessions: { rows } } });
	context.renderTopSessionsTable();
	assert.deepEqual(
		cells('top_sessions_tbody').map(([, app]) => app),
		['&lt;Long&gt;', 'Short']
	);
	assert.equal(rows[0].app, 'Short', 'the projection is left in its order');
	context.writeRows('no such table', [['x']], 1, 'ui_apps.empty_days');
});

/** An application as the table shows it. */
const appOf = (more = {}) => ({
	name: 'Mail',
	category: 'Work',
	score: 2,
	timeMs: HOUR,
	chars: 10,
	typingShare: 5,
	density: 1,
	sessions: 1,
	latencyMs: 100,
	hotstringShare: 1,
	fingerStreak: 1,
	holdMs: 80,
	destinations: [['Web', 2]],
	...more
});

test('the type of an application opens its editor, its row the details', () => {
	const { context, elements, posts } = open();
	const heard = [];
	const create = context.document.createElement;
	context.document.createElement = (tag) => {
		const node = create(tag);
		node.addEventListener = (type, listener) => heard.push([node.className, listener]);
		return node;
	};
	const opened = [];
	context.openAppDrilldown = (name) => opened.push(name);
	context.renderAppsTable(null, [appOf()]);
	assert.equal(elements.get('apps-tbody').children.length, 1);
	const [[type, edit], [, details]] = heard;
	assert.equal(type, 'app-cat-cell');
	posts.length = 0;
	let stopped = 0;
	edit({ stopPropagation: () => (stopped += 1) });
	assert.equal(stopped, 1, 'the row must not open as well');
	assert.deepEqual(
		posts.map(plain).map((post) => (typeof post === 'string' ? JSON.parse(post) : post)),
		[{ action: 'edit', app: 'Mail', cat: 'Work', score: 2 }]
	);
	assert.deepEqual(opened, []);
	details();
	assert.deepEqual(opened, ['Mail']);
	elements.delete('apps-tbody');
	context.renderAppsTable(null, [appOf()]);
	assert.equal(heard.length, 2, 'no row without a table');
});

test('the speed of a type is what was written in its time, none without time', () => {
	const { context, html, words } = open('cpm_by_category_chart');
	context.renderCpmByCategoryChart({
		rich: { by_category: { Work: { chars: 9, time_ms: 0 } } }
	});
	assert.ok(html('cpm_by_category_chart').includes(words('ui_apps.kpi_no_keystrokes')));
	const drawn = recordCharts(context);
	const by_category = {
		Work: { chars: 60, time_ms: HOUR },
		Play: { chars: 60, time_ms: HOUR / 2 }
	};
	context.renderCpmByCategoryChart({ rich: { by_category } });
	assert.deepEqual(plain(drawn.cpm_by_category_chart.points), [
		{ name: 'Play', value: 2 },
		{ name: 'Work', value: 1 }
	]);
});

test('the share of the text is zero where nothing was typed', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	const values = () => plain(drawn.time_and_text_chart.points).map((point) => point.values);
	context.renderTimeAndText(null, [appOf(), appOf({ name: 'Web', chars: 30 })]);
	assert.deepEqual(values(), [
		[50, 25],
		[50, 75]
	]);
	context.renderTimeAndText(null, [appOf({ chars: 0 })]);
	assert.deepEqual(values(), [[100, 0]]);
});

test('the windows typed in are ranked, those without a count left out', () => {
	const { context, cells } = open('top_windows_tbody');
	context.renderTopWindowsTable({
		apps: {
			Mail: { win_titles: { Inbox: { c: 2 }, Draft: { c: 5, ms: HOUR }, Seen: { ms: 1 } } },
			Web: {}
		}
	});
	assert.deepEqual(
		cells('top_windows_tbody').map(([title, app, chars]) => [title, app, chars]),
		[
			['Draft', 'Mail', '5'],
			['Inbox', 'Mail', '2']
		]
	);
});

test('the passages between applications are drawn, or said to be none', () => {
	const { context, html, words, cells } = open('sankey_container', 'app_pairs_tbody');
	context.renderSankey({ apps: { Mail: { switches: { Mail: 9, Web: 0 } }, Web: {} } });
	assert.ok(html('sankey_container').includes(words('ui_apps.empty_switches')));
	const apps = { Mail: { switches: { Web: 6, Mail: 9 } }, Web: { switches: { Mail: 2 } } };
	context.renderSankey({ apps });
	const thickness = [...html('sankey_container').matchAll(/stroke-width="([\d.]+)"/g)];
	assert.deepEqual(
		thickness.map(([, width]) => Number(width).toFixed(2)),
		['14.00', '4.67']
	);
	assert.ok(html('sankey_container').includes('<title>Mail → Web (6)</title>'));
	context.renderAppPairsTable({ apps });
	assert.deepEqual(
		cells('app_pairs_tbody').map((row) => row.slice(0, 3)),
		[
			['Mail', 'Web', '6'],
			['Web', 'Mail', '2']
		]
	);
});

/** The projection of one period of the comparison. */
const periodOf = (chars) => ({
	rich: { time: { focus_ms: HOUR, active_ms: 0 }, typing: { chars }, sessions: { count: 2 } }
});

/** The page of a comparison over a period, its two projections given. */
function comparison(period, date) {
	const page = open('compare-panel', 'compare-window', 'compare-rows');
	const { context, evaluate } = page;
	context.rankApps = (data) => (data.apps ? [{ score: 1, timeMs: HOUR }] : []);
	context.countSwitches = () => 0;
	const asked = [];
	context.getAggregatedData = () => {
		asked.push(evaluate('currentSelectedDate'));
		return periodOf(40);
	};
	context.__given = { period, date };
	evaluate(
		'currentCompareEnabled = true; currentPeriod = __given.period; currentSelectedDate = __given.date'
	);
	return { ...page, asked };
}

test('a period is set beside the one before it, and the selection comes back', () => {
	const { context, asked, cells, elements, evaluate } = comparison('week', '2026-03-14');
	context.renderComparator({ ...periodOf(50), apps: true });
	assert.deepEqual(asked, ['2026-03-07']);
	assert.equal(evaluate('currentSelectedDate'), '2026-03-14');
	const text = elements.get('compare-window').textContent;
	for (const day of ['08', '14', '01', '07']) assert.ok(text.includes(`${day}/03`), text);
	const changes = cells('compare-rows').map((row) => row.at(-1));
	assert.equal(changes[2], '+10 (+25 %)');
	assert.equal(changes[3], '0', 'nothing before, nothing now');
	assert.ok(changes[5].startsWith('+50'), 'the score is a share of the best one');
	context.renderComparator(periodOf(30));
	assert.equal(cells('compare-rows')[2].at(-1), '−10 (−25 %)');
});

test('one day is named once, and a period without a length or a date has no other', () => {
	const day = comparison('day', '2026-03-14');
	day.context.renderComparator(periodOf(40));
	assert.ok(!day.elements.get('compare-window').textContent.includes(' – '));
	for (const [period, date] of [
		['all', '2026-03-14'],
		['week', '']
	]) {
		const { context, asked, html, words, elements } = comparison(period, date);
		context.renderComparator(periodOf(40));
		assert.deepEqual(asked, []);
		assert.equal(elements.get('compare-window').textContent, words('ui_apps.empty_comparator'));
		assert.ok(html('compare-rows').includes(words('ui_apps.empty_comparator')));
	}
	const { context, evaluate, elements } = comparison('week', '2026-03-14');
	evaluate('currentCompareEnabled = false');
	context.renderComparator(periodOf(40));
	assert.equal(elements.get('compare-panel').hidden, true);
});

test('before any day has landed, the filters and the records are empty', () => {
	const { context, evaluate, html } = open('category-filter-buttons', 'weekday-filter-buttons');
	evaluate('manifestData = null');
	context.rebuildFilterButtons();
	assert.equal(html('category-filter-buttons'), '');
	assert.equal(html('weekday-filter-buttons').match(/<button/g).length, 7);
	assert.deepEqual(plain(context.recordedDays()), []);
	assert.equal(context.topKey(undefined), null);
	assert.deepEqual(plain(context.topKey({ a: 1, b: 3, c: 2 })), ['b', 3]);
});

test('a type a user left empty is that of the other ones, and a missing count is zero', () => {
	const { context, evaluate, html } = open('category-filter-buttons', 'weekday-filter-buttons');
	evaluate(
		"userCategories = { Mail: { type: '', score: 1 } }; manifestData = { '2026-03-01': null, '2026-03-02': { Mail: {} } }"
	);
	context.rebuildFilterButtons();
	assert.deepEqual(
		[...html('category-filter-buttons').matchAll(/data-cat="([^"]*)"/g)].map(([, name]) => name),
		[context._t('app_category.utility')]
	);
	assert.equal(context.format_int(undefined), '0');
	context._i18n_locale = '';
	assert.match(context.format_int(1234), /^1.?234$/);
});

run();
