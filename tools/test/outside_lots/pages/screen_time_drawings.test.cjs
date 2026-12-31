// tools/test/outside_lots/pages/screen_time_drawings.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen Time Drawings Test
 * DESCRIPTION:
 * What the page of the screen time draws of the days: the types, the days, the week,
 * the calendar and the hours of one day, each saying what it counts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { read } = require('../support/statistics_page.cjs');
const { plain } = require('../support/page_scripts.cjs');
const { HOUR, MINUTE, empty, open, rich } = require('../support/screen_time_cards.cjs');

const timeline = (date, rows) => rich({ timeline_day: { date, rows } });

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
			read(words.actions).includes("'calendar', 'time'") &&
				/aria-pressed="true" onclick="setMapMode\('calendar', 'chars'\)/.test(words.actions),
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
	assert.match(marks, /^<text/);
	assert.match(
		marks,
		/00h<\/text>(?:<text[^>]*>\d\dh<\/text>){7}<text[^>]*>dim/,
		'its head, then its rows'
	);
	assert.match(/<text[^>]*>00h/.exec(marks)[0], /text-anchor="middle"/);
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

test('the ribbon numbers its types by all their hours, and a long one numbers none', () => {
	const { context } = open('ribbon_container');
	let note;
	context.write_map = (_container, words) => (note = words.note);
	const used = { '01': { Play: 3 }, '02': { Work: 5 }, '03': { Play: 3 } };
	context.renderRibbon(rich({ ribbon: { '2026-03-01': used } }));
	assert.equal(note, '1 Play · 2 Work');
	// The time away is taken off each hour, so the hours are no whole numbers.
	const awake = 0.8060726274031126;
	const near = Object.entries({ 1: 728, 2: 775, 3: 1037, 4: 2526, 5: 14 }).map(([hour, ms]) => [
		`0${hour}`,
		{ [Number(hour) < 4 ? 'Play' : 'Work']: ms * awake }
	]);
	context.renderRibbon(rich({ ribbon: { '2026-03-01': Object.fromEntries(near) } }));
	assert.equal(note, '1 Work · 2 Play', 'the least time more is more');
	const days = Array.from({ length: 32 }, (_, index) =>
		new Date(Date.UTC(2026, 2, 1 + index)).toJSON().slice(0, 10)
	);
	context.renderRibbon(rich({ ribbon: Object.fromEntries(days.map((day) => [day, used])) }));
	assert.equal(note, '');
});

test('a day of a millisecond has its share of typing', () => {
	const { context, chart } = open('daily_active_ratio_chart');
	const day = { chars: 1, time_ms: 1, active_ms: 1, first_min: null, last_min: null };
	context.renderDailyTrajectories(rich({ by_date: { '2026-03-01': day, '2026-03-02': day } }));
	assert.deepEqual(
		chart('daily_active_ratio_chart').points.map(([, value]) => value),
		[100, 100]
	);
});
