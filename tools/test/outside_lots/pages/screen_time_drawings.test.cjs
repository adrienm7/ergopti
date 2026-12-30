// tools/test/outside_lots/pages/screen_time_drawings.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Drawings Test
 * DESCRIPTION:
 * What the cards of the screen-time window draw and write from a projection of
 * the filters: each value at its place, each table's figures, and the sentence
 * that says why a card is empty.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { read, screenTimePage } = require('../support/statistics_page.cjs');
const { plain } = require('../support/page_scripts.cjs');

const HOUR = 3600000;
const MINUTE = 60000;

/** The page with these places; the charts asked for are kept, by the place they went to. */
function open(...ids) {
	const page = screenTimePage(ids);
	const charts = [];
	const keep = (kind) => (chart, size) =>
		`<chart ${charts.push({ kind, chart, size: plain(size ?? null) })}>`;
	for (const kind of ['columns', 'donut']) page.context.AnswerCharts[kind] = keep(kind);
	for (const kind of ['stacked', 'pairs', 'spans']) page.context.CardCharts[kind] = keep(kind);
	return {
		...page,
		/** The chart written in a place, its values as they are read. */
		chart(id) {
			const found = /<chart (\d+)>/.exec(page.elements.get(id).innerHTML);
			assert.ok(found, `${id} holds ${page.html(id)}`);
			const { kind, chart, size } = charts[found[1] - 1];
			const { format, axis, share, label, head, valuesLabel, points, ...more } = chart;
			assert.equal(read(valuesLabel), 'common.chart_values');
			return {
				kind,
				size,
				label: read(label),
				head: plain(head).map(read),
				points: plain(points).map(({ name, value, values }) => [read(name), values ?? value]),
				format: (value) => read(format(value)),
				...(axis && { axis: (value) => read(axis(value)) }),
				...(share && { share: (value) => read(share(value)) }),
				...plain(more)
			};
		},
		/** The cells of a table, row by row, then the ones aligned as figures. */
		table(id) {
			const html = page.html(id);
			const rows = [...html.matchAll(/<tr>(.*?)<\/tr>/gs)].map(([, row]) =>
				[...row.matchAll(/<td([^>]*)>(.*?)<\/td>/gs)].map(([, attributes, text]) => [
					text,
					attributes === ' class="num"'
				])
			);
			return {
				rows: rows.map((cells) => cells.map(([text]) => text)),
				figures: (rows[0] ?? []).map(([, figure]) => figure)
			};
		}
	};
}
const empty = (key) => `<p class="chart-empty">${key}</p>`;
const rich = (values, apps = {}) => ({ apps, timeline: {}, rich: values });

test('a card is drawn at its width, and one that is not laid out at a usual one', () => {
	const { context, elements, html } = open('card');
	const sizes = [];
	const draw = (size) => (sizes.push(plain(size)), 'drawn');
	context.drawCard('card', draw);
	elements.get('card').clientWidth = 320;
	context.drawCard('card', draw);
	context.drawCard('no such card', draw);
	assert.deepEqual(sizes, [
		{ width: 600, height: 190 },
		{ width: 320, height: 190 }
	]);
	context.emptyCard('card', '<key>');
	assert.equal(html('card'), empty('&lt;key&gt;'));
	context.emptyCard('no such card', 'key');
});

test('an hour is one word, never cut at the end of a line', () => {
	const { context } = open();
	assert.equal(context.hourName(0), '00\u00a0h');
	assert.equal(context.hourName(23), '23\u00a0h');
});

test('a type keeps its part from the share to the days', () => {
	const { context, chart, set } = open('types_chart', 'timeline_stacked_chart');
	set({ currentPeriod: 'week' });
	const by_category = {
		Work: { time_ms: HOUR },
		Play: { time_ms: 3 * HOUR },
		Idle: { time_ms: 0 }
	};
	const timeline = {
		'2026-03-02': { Work: HOUR },
		'2026-03-01': { Play: 3 * HOUR, Idle: 0 }
	};
	context.renderTypes({ ...rich({ by_category }), timeline });
	const shares = chart('types_chart');
	assert.deepEqual(
		[shares.kind, shares.label, shares.head, shares.points],
		[
			'donut',
			'ui_apps.chart_time_by_cat',
			['ui_apps.col_category', 'ui_apps.col_duration'],
			[
				['Play', 3 * HOUR],
				['Work', HOUR]
			]
		]
	);
	assert.equal(shares.share(0.254), '25 %');
	assert.equal(shares.format(HOUR), '1 h 00');
	const days = chart('timeline_stacked_chart');
	assert.deepEqual(
		[days.kind, days.id, days.label, days.head, days.points, days.size],
		[
			'stacked',
			'timeline_stacked_chart_values',
			'ui_apps.chart_cat_evolution',
			['ui_apps.col_day', 'Play', 'Work'],
			[
				['1 mars', [3, 0]],
				['2 mars', [0, 1]]
			],
			{ width: 600, height: 190 }
		]
	);
	assert.equal(days.format(1), '1 h 00');
	assert.equal(days.axis(2), '2 h');

	// One day alone is told hour by hour; short times are read in minutes.
	set({ currentPeriod: 'day' });
	const short = { ...rich({ by_category }), timeline: { '09': { Work: 6 * MINUTE }, 14: {} } };
	context.renderTypes(short);
	const hours = chart('timeline_stacked_chart');
	assert.deepEqual(hours.head[0], 'ui_typing.answer.hour');
	assert.deepEqual(hours.points, [
		['09 h', [0, 6]],
		['14 h', [0, 0]]
	]);
	assert.equal(hours.axis(2), '2 min');
});

test('a period without any type says so in both cards', () => {
	const { context, html } = open('types_chart', 'timeline_stacked_chart');
	context.renderTypes(rich({ by_category: { Work: { time_ms: 0 } } }));
	for (const id of ['types_chart', 'timeline_stacked_chart'])
		assert.equal(html(id), empty('ui_apps.empty_period'));
});

test('the days draw their text, their typing and their first and last keys', () => {
	const ids = ['daily_trio_chart', 'daily_active_ratio_chart', 'daily_bounds_chart'];
	const { context, chart } = open(...ids);
	const day = (chars, active, first_min, last_min) => ({
		chars,
		time_ms: HOUR,
		active_ms: active * HOUR,
		first_min,
		last_min
	});
	const by_date = {
		'2026-03-01': day(1200, 0.125, 545, 1130),
		'2026-03-02': day(0, 0, null, null)
	};
	context.renderDailyTrajectories(rich({ by_date }));
	const [text, ratio, bounds] = ids.map(chart);
	assert.deepEqual(
		[text.kind, text.label, text.head, text.points, text.ordered, text.size],
		[
			'columns',
			'ui_typing.answer.records_chart',
			['ui_apps.col_day', 'ui_apps.col_chars'],
			[
				['1 mars', 1200],
				['2 mars', 0]
			],
			true,
			{ width: 600, height: 190 }
		]
	);
	assert.equal(text.format(1200), '1 200');
	assert.deepEqual(
		[ratio.label, ratio.head[1], ratio.points.map(([, value]) => value)],
		['ui_apps.col_typing_pct', 'ui_apps.col_typing_pct', [12.5, 0]]
	);
	assert.deepEqual([ratio.format(12.5), ratio.axis(12.5)], ['12,5 %', '13 %']);
	assert.deepEqual(
		[bounds.kind, bounds.id, bounds.label, bounds.head, bounds.points],
		[
			'spans',
			'daily_bounds_values',
			'ui_apps.chart_wake_sleep',
			['ui_apps.col_day', 'ui_apps.ds_first_key', 'ui_apps.ds_last_key'],
			[['1 mars', [545, 1130]]]
		]
	);
	assert.deepEqual([bounds.format(545), bounds.axis(60)], ['09:05', '01:00']);
	assert.deepEqual(bounds.size, { width: 600, height: 190 });
});

test('the week is a square per hour, each saying what it counts', () => {
	const { context, html } = open('hour_weekday_heatmap_container');
	context.weekday_names = () => ['mon', 'tue'];
	let drawn;
	context.draw_week_hours = (matrix, count) => {
		drawn = { matrix: plain(matrix), words: [0, 7].map(count).map(read) };
		return { width: 1, height: 1, marks: '', tips: [] };
	};
	const written = [];
	context.write_map = (...given) => written.push(given);
	context.renderHourWeekdayHeatmap(
		rich({ hour_weekday: { '00|0': { chars: 7, time_ms: 5 }, '23|1': { chars: 3, time_ms: 9 } } })
	);
	assert.equal(drawn.matrix.length, 2);
	assert.deepEqual([drawn.matrix[0].length, drawn.matrix[0][0], drawn.matrix[1][23]], [24, 7, 3]);
	assert.equal(drawn.matrix[0][1], 0);
	assert.deepEqual(drawn.words, ['0 ui_apps.col_chars', '7 ui_apps.col_chars']);
	const [[container, words]] = written;
	assert.equal(container.innerHTML, html('hour_weekday_heatmap_container'));
	assert.deepEqual([words.id, read(words.title)], ['hour_weekday', 'ui_apps.chart_hour_weekday']);
	assert.equal(
		read(words.actions),
		'<p class="mode-group">' +
			'<button type="button" class="filter-btn" aria-pressed="false" onclick="setMapMode(\'week\', \'time\')">ui_apps.btn_mode_time</button>' +
			'<button type="button" class="filter-btn active" aria-pressed="true" onclick="setMapMode(\'week\', \'chars\')">ui_apps.btn_mode_chars</button></p>'
	);
});

test('the calendar adds the applications of a day, and shows its last weeks', () => {
	const { context, set } = open('activity_calendar_container');
	const seen = [];
	context.draw_calendar = (days, count) => seen.push(plain(days), read(count(0))) && 'the map';
	context.write_map = (container, words, drawing) =>
		seen.push([
			words.id,
			read(words.title),
			read(words.actions).includes("'calendar', 'time'"),
			drawing
		]);
	context.show_latest_weeks = (container) => seen.push(container);
	const day = { Mail: { chars: 2 }, Web: { chars: 3 }, _sys: { chars: 50 } };
	set({ manifestData: { '2026-03-01': day, '2026-03-02': { Mail: {} } } });
	context.renderActivityCalendar();
	assert.deepEqual(seen.slice(0, 3), [
		{ '2026-03-01': 5, '2026-03-02': 0 },
		'0 ui_apps.col_chars',
		['activity_calendar', 'ui_apps.chart_activity_cal', true, 'the map']
	]);
	assert.equal(seen[3], context.document.getElementById('activity_calendar_container'));
});

test('a map that is not on the page is not drawn', () => {
	const { context } = open();
	context.write_map = () => assert.fail('nothing to write in');
	const data = rich({ hour_weekday: {}, ribbon: { '2026-03-01': {} } });
	context.renderHourWeekdayHeatmap(data);
	context.renderActivityCalendar();
	context.renderRibbon(data);
	context.renderSessionBoxplots(data);
	context.renderSankey(data);
	context.renderComparator(data);
});

const timeline = (date, rows) => rich({ timeline_day: { date, rows } });

test('one day hour by hour names its applications, under its date', () => {
	const { context, chart, html } = open('day_timeline_container');
	context.renderDayTimeline(
		timeline('2026-03-01', [
			{ app: 'Web', hour: '09', ms: 6 * MINUTE },
			{ app: 'Mail', hour: '09', ms: 12 * MINUTE },
			{ app: 'Mail', hour: '23', ms: 3 * MINUTE },
			{ app: 'Mail', hour: '23', ms: 3 * MINUTE }
		])
	);
	const day = chart('day_timeline_container');
	const caption = 'ui_apps.col_day : 01/03/2026';
	assert.ok(
		html('day_timeline_container').startsWith(`<p class="chart-caption">${caption}</p><chart`)
	);
	assert.equal(day.label, `ui_apps.chart_annotated_strip. ${caption}`);
	assert.deepEqual(day.head, ['ui_typing.answer.hour', 'Mail', 'Web']);
	assert.deepEqual(
		[day.points[9], day.points[23]],
		[
			['09 h', [12, 6]],
			['23 h', [6, 0]]
		]
	);
});

test('a day without a date, or without an application, says which', () => {
	const { context, html } = open('day_timeline_container');
	context.renderDayTimeline(timeline('', []));
	assert.equal(html('day_timeline_container'), empty('ui_apps.empty_day'));
	context.renderDayTimeline(timeline('2026-03-01', [{ app: 'Mail', hour: '09', ms: 0 }]));
	assert.equal(html('day_timeline_container'), empty('ui_apps.col_day : 01/03/2026'));
	open().context.renderDayTimeline(timeline('2026-03-01', []));
});

test('the ribbon draws a day per row, an hour per square, darker with use', () => {
	const { context, html } = open('ribbon_container');
	let map;
	context.write_map = (container, words, drawing) => (map = { words, drawing });
	context.weekday_names = () => ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];
	context.renderRibbon(
		rich({
			ribbon: {
				'2026-03-02': { '01': { Play: HOUR / 4 } },
				'2026-03-01': { '00': { Work: HOUR / 5, Play: HOUR / 10 }, 23: { Work: 2 * HOUR } }
			}
		})
	);
	assert.deepEqual([map.words.id, read(map.words.title)], ['ribbon', 'ui_apps.chart_day_strip']);
	assert.equal(map.words.note, '1 Work · 2 Play', 'the most used type is the first number');
	const { width, height, marks, tips } = map.drawing;
	assert.deepEqual([width, height, tips.length], [702, 62, 48]);
	const said = tips.map(read);
	assert.equal(said[0], 'dim 01/03 · 00h — Work (18 min)');
	assert.equal(said[23], 'dim 01/03 · 23h — Work (2 h 00)');
	assert.equal(said[24], 'lun 02/03 · 00h — 0');
	assert.equal(said[25], 'lun 02/03 · 01h — Play (15 min)');
	// Every square: its place, its size and its tint.
	const squares = [...marks.matchAll(/<rect[^>]*>/g)].map(([rect]) => {
		const value = (name) => new RegExp(` ${name}="([^"]*)"`).exec(rect)[1];
		return [value('class'), ...['x', 'y', 'width', 'height'].map((name) => Number(value(name)))];
	});
	assert.equal(squares.length, 48);
	const tint = ([name]) => /heat-\w+/.exec(name)[0];
	assert.deepEqual(squares[0].slice(1), [78, 18, 24, 20]);
	assert.deepEqual(squares[1].slice(1), [104, 18, 24, 20]);
	assert.deepEqual(squares[24].slice(1), [78, 40, 24, 20]);
	assert.deepEqual(
		[0, 1, 23, 25].map((index) => tint(squares[index])),
		['heat-2', 'heat-none', 'heat-6', 'heat-2']
	);
	const texts = [...marks.matchAll(/<text([^>]*)>([^<]*)<\/text>/g)].map(([, given, text]) => [
		text,
		...['x', 'y'].map((name) => Number(new RegExp(` ${name}="([^"]*)"`).exec(given)[1])),
		/class="on-([^"]*)"/.exec(given)?.[1] ?? null
	]);
	const heads = texts.filter(([text]) => /^\d\dh$/.test(text));
	assert.deepEqual(
		heads.map(([text]) => text),
		['00h', '03h', '06h', '09h', '12h', '15h', '18h', '21h']
	);
	assert.deepEqual(heads[1].slice(1, 3), [168, 12]);
	assert.deepEqual(
		texts.filter(([text]) => / /.test(text)),
		[
			['dim 01/03', 0, 32, null],
			['lun 02/03', 0, 54, null]
		]
	);
	assert.deepEqual(
		texts.filter(([, , , on]) => on),
		[
			['1', 90, 32, 'heat-2'],
			['1', 688, 32, 'heat-6'],
			['2', 116, 54, 'heat-2']
		]
	);
	context.renderRibbon(rich({ ribbon: {} }));
	assert.equal(html('ribbon_container'), empty('ui_apps.empty_activity'));
});

test('each step of an hour used has its own tint', () => {
	const { context } = open('ribbon_container');
	let marks;
	context.write_map = (_container, _words, drawing) => (marks = drawing.marks);
	const minutes = [0, 1, 12, 13, 24, 36, 48, 60];
	const hours = Object.fromEntries(
		minutes.map((used, hour) => [`0${hour}`, { Work: used * MINUTE }])
	);
	context.renderRibbon(rich({ ribbon: { '2026-03-01': hours } }));
	const tints = [...marks.matchAll(/<rect[^>]*heat-(\w+)/g)].map(([, tint]) => tint);
	assert.deepEqual(tints.slice(0, 9), ['none', '1', '1', '2', '2', '3', '4', '6', 'none']);
});

test('the boxes of the sessions hold the half of them that is in the middle', () => {
	const { context, html } = open('session_boxplot_container');
	const id = 'session_boxplot_container';
	context.ErgoptiChartValues.markup = (name, tips) => ({
		attribute: ` data-values="${name}"`,
		html: tips.map((tip) => `[${tip}]`).join('')
	});
	const minutes = (...values) => values.map((value) => value * MINUTE);
	const apps = {
		Few: { time_ms: 9 * HOUR, session_durations: minutes(1, 2, 3, 0, -1) },
		'<Mail>': { time_ms: HOUR, session_durations: minutes(50, 10, 20, 30, 40) },
		Web: { time_ms: 2 * HOUR, session_durations: minutes(100, 100, 100, 100) },
		None: { time_ms: HOUR }
	};
	context.renderSessionBoxplots(rich({}, apps));
	const markup = html(id);
	assert.match(
		markup,
		/^<svg class="box-plot" role="img" aria-label="ui_apps\.chart_session_durations" data-values="session_boxplot_values" viewBox="0 0 760 72">/
	);
	assert.ok(markup.endsWith('<p class="chart-caption">ui_apps.boxplot_scale max=1 h 40</p>'));
	assert.ok(markup.includes('[<Mail> — ui_apps.boxplot_tip n=5 med=30 min q1=20 min q3=40 min]'));
	assert.ok(markup.indexOf('Web') < markup.indexOf('Mail'), 'the most used application is first');
	// The scale: 596 wide for the longest session, from x = 160.
	const x = (minute) => 160 + (minute / 100) * 596;
	const lines = [
		...markup.matchAll(
			/<line( class="strong")? x1="([\d.]+)" x2="([\d.]+)" y1="([\d.]+)" y2="([\d.]+)"\/>/g
		)
	]
		.map(([, strong, ...places]) => [Boolean(strong), ...places.map(Number)])
		.slice(4);
	assert.deepEqual(
		lines.map(([strong, ...places]) => [
			strong,
			...places.map((place) => Math.round(place * 10) / 10)
		]),
		[
			[false, x(10), x(50), 54, 54],
			[false, x(10), x(10), 48, 60],
			[false, x(50), x(50), 48, 60],
			[true, x(30), x(30), 42, 66]
		].map(([strong, ...places]) => [strong, ...places.map((place) => Math.round(place * 10) / 10)])
	);
	const boxes = [
		...markup.matchAll(
			/<rect class="tint-3" x="([\d.]+)" y="([\d.]+)" width="([\d.]+)" height="20" rx="3"\/>/g
		)
	];
	assert.deepEqual(
		boxes.map(([, ...places]) => places.map((place) => Math.round(place * 10) / 10)),
		[[756, 8, 2], [x(20), 44, x(40) - x(20)].map((place) => Math.round(place * 10) / 10)],
		'a box is never thinner than two'
	);
	assert.match(
		markup,
		/<rect class="tip-area" x="160" y="36" width="600" height="36"><title>&lt;Mail&gt; — ui_apps\.boxplot_tip/
	);
	assert.match(markup, /<text[^>]* x="150" y="58"[^>]*>&lt;Mail&gt;<\/text>/);

	const many = Object.fromEntries(
		Array.from({ length: 12 }, (_, index) => [
			`App ${index}`,
			{ time_ms: index, session_durations: minutes(1, 1, 1, 1) }
		])
	);
	context.renderSessionBoxplots(rich({}, many));
	assert.match(html(id), /viewBox="0 0 760 360"/, 'ten applications at most');
	context.renderSessionBoxplots(rich({}, { Few: apps.Few }));
	assert.equal(html(id), empty('ui_apps.empty_boxplot'));
});

test('a value between two sessions is read between them', () => {
	const { context } = open();
	assert.equal(context.quantile([10, 20, 30, 40], 0.25), 17.5);
	assert.equal(context.quantile([10, 20, 30, 40], 0.5), 25);
	assert.equal(context.quantile([10, 20, 30, 40], 1), 40);
	assert.equal(context.quantile([10], 0.5), 10);
});

test('the tables write their figures at the right, and say when they are empty', () => {
	const ids = ['top_days_tbody', 'top_sessions_tbody', 'top_windows_tbody', 'app_pairs_tbody'];
	const { context, table, html } = open(...ids);
	const day = { chars: 1200, time_ms: HOUR, switches: '3', sessions: 2 };
	context.renderTopDaysTable(rich({ by_date: { '2026-03-01': day } }));
	assert.deepEqual(table('top_days_tbody'), {
		rows: [['01/03/2026', '1 200', '1 h 00', '3', '2']],
		figures: [false, true, true, true, true]
	});
	const session = { date: '2026-03-01', app: '<Mail>', ms: HOUR, chars: 1200 };
	context.renderTopSessionsTable(rich({ sessions: { rows: [session] } }));
	assert.deepEqual(table('top_sessions_tbody'), {
		rows: [['01/03/2026', '&lt;Mail&gt;', '1 h 00', '1 200']],
		figures: [false, false, true, true]
	});
	context.renderTopWindowsTable(
		rich({}, { '<Mail>': { win_titles: { '<Inbox>': { c: 1200, ms: HOUR } } } })
	);
	assert.deepEqual(table('top_windows_tbody'), {
		rows: [['&lt;Inbox&gt;', '&lt;Mail&gt;', '1 200', '1 h 00']],
		figures: [false, false, true, true]
	});
	context.renderAppPairsTable(rich({}, { '<Mail>': { switches: { '<Web>': 3, Chat: 1 } } }));
	assert.deepEqual(table('app_pairs_tbody'), {
		rows: [
			['&lt;Mail&gt;', '&lt;Web&gt;', '3', '75,0 %'],
			['&lt;Mail&gt;', 'Chat', '1', '25,0 %']
		],
		figures: [false, false, true, true]
	});
	const none = (key) => `<tr><td colspan="8" class="chart-empty">${key}</td></tr>`;
	const nothing = rich({ by_date: {}, sessions: { rows: [] } });
	for (const [render, id, key] of [
		['renderTopDaysTable', 'top_days_tbody', 'ui_apps.empty_days'],
		['renderTopSessionsTable', 'top_sessions_tbody', 'ui_apps.empty_sessions'],
		['renderTopWindowsTable', 'top_windows_tbody', 'ui_apps.empty_windows'],
		['renderAppPairsTable', 'app_pairs_tbody', 'ui_apps.empty_app_switches']
	]) {
		context[render](nothing);
		assert.equal(html(id), none(key));
	}
});

test('a table keeps the first of a long list', () => {
	const { context, table } = open(
		'top_days_tbody',
		'top_sessions_tbody',
		'top_windows_tbody',
		'app_pairs_tbody'
	);
	const names = Array.from({ length: 40 }, (_, index) => String(index + 10));
	const by = (value) => Object.fromEntries(names.map((name) => [name, value(Number(name))]));
	const days = Object.fromEntries(
		names.map((_, index) => [
			new Date(Date.UTC(2026, 0, 1 + index)).toJSON().slice(0, 10),
			{ chars: index, time_ms: 0 }
		])
	);
	context.renderTopDaysTable(rich({ by_date: days }));
	assert.equal(table('top_days_tbody').rows.length, 20);
	const rows = names.map((app) => ({ date: '2026-03-01', app, ms: Number(app), chars: 0 }));
	context.renderTopSessionsTable(rich({ sessions: { rows } }));
	assert.equal(table('top_sessions_tbody').rows.length, 30);
	context.renderTopWindowsTable(rich({}, { Mail: { win_titles: by((c) => ({ c })) } }));
	assert.equal(table('top_windows_tbody').rows.length, 30);
	context.renderAppPairsTable(rich({}, { Mail: { switches: by((count) => count) } }));
	assert.equal(table('app_pairs_tbody').rows.length, 30);
});

const appRow = (more) => ({
	name: '<Mail>',
	category: '<Work>',
	score: 2,
	timeMs: HOUR,
	typingShare: 12.5,
	density: 40,
	sessions: 3,
	latencyMs: 120,
	hotstringShare: 5,
	fingerStreak: 7,
	holdMs: 80,
	destinations: [
		['Web', 2],
		['Chat', 1]
	],
	...more
});

test('the row of an application gives its figures, a dash where nothing was measured', () => {
	const { context, elements, set } = open();
	const body = elements.get('apps-tbody');
	const cells = () =>
		body.children.map((row) =>
			row.children.map((cell) => [cell.className, read(cell.innerHTML || cell.textContent)])
		);
	set({ appIcons: { '<Mail>': 'data:"x"' } });
	context.renderAppsTable(null, [appRow()]);
	assert.equal(read(body.children[0].title), 'ui_apps.row_tooltip name=<Mail>');
	assert.deepEqual(cells(), [
		[
			[
				'app-name-cell',
				'<button type="button" class="app-cell-btn app-name-btn"><img class="app-icon" src="data:&quot;x&quot;" alt="" />&lt;Mail&gt;</button>'
			],
			[
				'app-cat-cell',
				'<button type="button" class="app-cell-btn app-cat-btn" title="ui_apps.cat_edit_tooltip">&lt;Work&gt; ✎</button>'
			],
			['app-time-cell num', '1 h 00'],
			['num', '12,5 %'],
			['num', '40'],
			['num', '3'],
			['num', read(context.duration_text(120))],
			['num', '5,0 %'],
			['num', '7'],
			['num', read(context.duration_text(80))],
			['app-dest-cell', 'Web (2), Chat (1)']
		]
	]);
	const none = {
		density: 0,
		sessions: 0,
		latencyMs: null,
		hotstringShare: 0,
		fingerStreak: 0,
		holdMs: null,
		destinations: []
	};
	context.renderAppsTable(null, [appRow({ name: 'toString', ...none })]);
	const [[name, , , , ...figures]] = cells();
	assert.ok(!name[1].includes('<img'), 'an application without an icon shows none');
	assert.deepEqual(
		figures.map(([, text]) => text),
		Array(7).fill('—')
	);
	context.renderAppsTable(null, [appRow({ latencyMs: 0, holdMs: 0 })]);
	assert.notEqual(cells()[0][6][1], '—', 'a measured zero is a figure');
	context.renderAppsTable(null, []);
	assert.equal(
		read(body.innerHTML),
		'<tr><td colspan="11" class="chart-empty">ui_apps.empty_period</td></tr>'
	);
});

test('time and text are compared for the first applications', () => {
	const { context, chart, html } = open('time_and_text_chart');
	const apps = Array.from({ length: 10 }, (_, index) => ({
		name: `App ${index}`,
		timeMs: 1,
		chars: 1
	}));
	context.renderTimeAndText(null, apps);
	const drawn = chart('time_and_text_chart');
	assert.deepEqual(
		[drawn.kind, drawn.label, drawn.head, drawn.points.length, drawn.points[0]],
		[
			'pairs',
			'ui_apps.chart_time_and_text',
			['ui_apps.col_app', 'ui_apps.share_of_time', 'ui_apps.share_of_text'],
			8,
			['App 0', [10, 10]]
		]
	);
	assert.equal(drawn.format(12.5), '12,5 %');
	assert.deepEqual(drawn.size, { width: 600, height: 190 });
	context.renderTimeAndText(null, []);
	assert.equal(html('time_and_text_chart'), empty('ui_apps.empty_period'));
});

test('a speed is the text of a minute on screen, by type and by hour', () => {
	const { context, chart, html } = open('cpm_by_category_chart', 'cpm_by_hour_chart');
	const typed = (chars, minutes) => ({ chars, time_ms: minutes * MINUTE });
	context.renderCpmByCategoryChart(
		rich({ by_category: { Slow: typed(10, 1), Fast: typed(60, 2), Mute: typed(0, 1) } })
	);
	const types = chart('cpm_by_category_chart');
	assert.deepEqual(
		[types.kind, types.label, types.head, types.points, types.ordered],
		[
			'columns',
			'ui_apps.chart_speed_by_cat',
			['ui_apps.col_category', 'ui_apps.ds_speed'],
			[
				['Fast', 30],
				['Slow', 10]
			],
			undefined
		]
	);
	assert.deepEqual([types.format(1200), types.axis(1200)], ['ui_apps.value_cpm n=1 200', '1 200']);
	assert.deepEqual(types.size, { width: 600, height: 190 });
	context.renderCpmByHourChart(rich({ by_hour: { '09': typed(60, 2), 10: typed(5, 0) } }));
	const hours = chart('cpm_by_hour_chart');
	assert.deepEqual(
		[
			hours.label,
			hours.head[0],
			hours.points.length,
			hours.points[9],
			hours.points[10],
			hours.ordered
		],
		['ui_apps.chart_speed_by_hour', 'ui_typing.answer.hour', 24, ['09 h', 30], ['10 h', 0], true]
	);
	context.renderCpmByHourChart(rich({ by_hour: { '09': typed(0, 2) } }));
	assert.equal(html('cpm_by_hour_chart'), empty('ui_apps.kpi_no_keystrokes'));
	context.renderCpmByCategoryChart(rich({ by_category: {} }));
	assert.equal(html('cpm_by_category_chart'), empty('ui_apps.kpi_no_keystrokes'));
});

test('a band goes from one application to another, as thick as its passages are many', () => {
	const { context, html } = open('sankey_container');
	context.ErgoptiChartValues.markup = (name, words) => ({
		attribute: ` data-values="${name}"`,
		html: words.map((word) => `[${word}]`).join('')
	});
	const apps = {
		Mail: { switches: { Web: 8, '<Chat>': 2 } },
		Web: { switches: { Mail: 4, '<Chat>': 0.4 } }
	};
	context.renderSankey(rich({}, apps));
	const markup = html('sankey_container');
	assert.match(
		markup,
		/^<svg class="flows" role="img" aria-label="ui_apps\.chart_app_switches" data-values="sankey_values" viewBox="0 0 720 96">/
	);
	assert.ok(
		markup.endsWith('</svg>[Mail → Web (8)][Web → Mail (4)][Mail → <Chat> (2)][Web → <Chat> (0.4)]')
	);
	const bands = [
		...markup.matchAll(
			/<path class="flow" d="([^"]*)" stroke-width="([\d.]+)"><title>([^<]*)<\/title><\/path>/g
		)
	];
	assert.deepEqual(
		bands.map(([, , ...words]) => words),
		[
			['14', 'Mail → Web (8)'],
			['7', 'Web → Mail (4)'],
			['3.5', 'Mail → &lt;Chat&gt; (2)'],
			['1.5', 'Web → &lt;Chat&gt; (0.4)']
		]
	);
	assert.equal(bands[1][1], 'M 212 48 C 280 48, 440 48, 508 48');
	assert.equal(bands[2][1], 'M 212 16 C 280 16, 440 80, 508 80');
	const nodes = [
		...markup.matchAll(/<rect class="tint-1" x="(\d+)" y="(\d+)" width="12" height="20" rx="3"\/>/g)
	];
	assert.deepEqual(
		nodes.map(([, ...places]) => places.map(Number)),
		[
			[200, 6],
			[200, 38],
			[508, 6],
			[508, 38],
			[508, 70]
		]
	);
	const names = [...markup.matchAll(/<text([^>]*)>([^<]*)<\/text>/g)].map(([, given, text]) => [
		text,
		...['x', 'y', 'text-anchor'].map((name) => new RegExp(` ${name}="([^"]*)"`).exec(given)[1])
	]);
	assert.deepEqual(names, [
		['Mail', '194', '20', 'end'],
		['Web', '194', '52', 'end'],
		['Web', '526', '20', 'start'],
		['Mail', '526', '52', 'start'],
		['&lt;Chat&gt;', '526', '84', 'start']
	]);
	const many = Object.fromEntries(
		Array.from({ length: 25 }, (_, index) => [`App ${index}`, index + 1])
	);
	context.renderSankey(rich({}, { Mail: { switches: many } }));
	assert.equal(html('sankey_container').match(/<path/g).length, 18);
	context.renderSankey(rich({}, {}));
	assert.equal(html('sankey_container'), empty('ui_apps.empty_switches'));
});

test('two periods are compared figure by figure', () => {
	const { context, elements, table, set } = open('compare-panel', 'compare-window', 'compare-rows');
	const period = (apps, focus_ms, active_ms, chars, count, switches) => ({
		apps: { Mail: { switches: { Web: switches } } },
		ranked: apps,
		rich: { time: { focus_ms, active_ms }, typing: { chars }, sessions: { count } }
	});
	context.rankApps = (data) => data.ranked;
	const before = period([{ score: 2, timeMs: HOUR }], HOUR, HOUR, 1000, 4, 0);
	const now = period(
		[
			{ score: 2, timeMs: HOUR },
			{ score: 0, timeMs: 3 * HOUR }
		],
		2 * HOUR,
		HOUR,
		500,
		5,
		3
	);
	context.getAggregatedData = () => before;
	set({ currentCompareEnabled: true, currentPeriod: 'week', currentSelectedDate: '2026-03-14' });
	context.renderComparator(now);
	assert.equal(elements.get('compare-panel').hidden, false);
	assert.equal(
		read(elements.get('compare-window').textContent),
		'ui_apps.cmp_window cur=08/03/2026 – 14/03/2026 prev=01/03/2026 – 07/03/2026'
	);
	assert.deepEqual(table('compare-rows'), {
		rows: [
			['ui_apps.cmp_focus_time', '2 h 00', '1 h 00', '+1 h 00 (+100 %)'],
			['ui_apps.cmp_active_time', '1 h 00', '1 h 00', '0 min (0 %)'],
			['ui_apps.cmp_chars', '500', '1 000', '−500 (−50 %)'],
			['ui_apps.cmp_switches', '3', '0', '+3'],
			['ui_apps.cmp_sessions', '5', '4', '+1 (+25 %)'],
			['ui_apps.cmp_productivity', '25 %', '100 %', '−75 % (−75 %)']
		],
		figures: [false, true, true, true]
	});
	set({ currentPeriod: 'no such period' });
	context.renderComparator(now);
	assert.equal(read(elements.get('compare-window').textContent), 'ui_apps.empty_comparator');
	assert.deepEqual(table('compare-rows').rows, [['ui_apps.empty_comparator']]);
});

test('a card drawn again keeps its values open, one without any stays closed', () => {
	const { context, elements } = open('card');
	const card = elements.get('card');
	const asked = [];
	let details = { open: true };
	card.querySelector = (selector) => (asked.push(selector), details);
	context.drawCard('card', () => ((details = { open: false }), 'new'));
	assert.equal(details.open, true);
	assert.deepEqual([...new Set(asked)], ['details']);
	context.drawCard('card', () => ((details = { open: false }), 'new'));
	details.open = false;
	context.drawCard('card', () => ((details = { open: false }), 'new'));
	assert.equal(details.open, false, 'what the reader closed stays closed');
});

test('four parts are named, a fifth too when it is the last one', () => {
	const { context } = open();
	const names = (count) =>
		plain(
			context.gatherParts(
				Object.fromEntries([...'abcdefgh'].slice(0, count).map((name, index) => [name, 9 - index]))
			).names
		).map(read);
	assert.deepEqual(names(4), ['a', 'b', 'c', 'd']);
	assert.deepEqual(names(5), ['a', 'b', 'c', 'd', 'e']);
	assert.deepEqual(names(6), ['a', 'b', 'c', 'd', 'ui_apps.others']);
});

test('one day alone draws nothing day by day', () => {
	const { context, html } = open('daily_trio_chart', 'daily_bounds_chart');
	const day = { chars: 1, time_ms: 1, active_ms: 1, first_min: 1, last_min: 2 };
	context.renderDailyTrajectories(rich({ by_date: { '2026-03-01': day } }));
	assert.deepEqual([html('daily_trio_chart'), html('daily_bounds_chart')], ['', '']);
});

test('a millisecond is a time, and a map says it', () => {
	const { context } = open();
	assert.equal(read(context.mapCount('time', 1)), read(context.formatDuration(1)));
	assert.equal(context.mapCount('time', 0), '0');
});
