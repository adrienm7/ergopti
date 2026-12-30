// tools/test/outside_lots/pages/screen_time_answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Answers Test
 * DESCRIPTION:
 * Each view of the screen-time window opens with a sentence, a figure and a
 * drawing. They are computed from what was recorded: a wrong share or a wrong
 * hour is a false claim about the user's day.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { screenTimePage } = require('../support/statistics_page.cjs');
const { plain } = require('../support/page_scripts.cjs');

const HOUR = 3600000;
const MINUTE = 60000;
const NOTHING = { title: 'ui_typing.answer.nothing' };

const page = screenTimePage();
const { context, read, set } = page;
for (const draw of ['columns', 'donut'])
	context.AnswerCharts[draw] = (chart, size) => ({ draw, chart, size });

/** One application as the page ranks them. */
const app = (name, hours, more) => ({ name, timeMs: hours * HOUR, chars: 0, score: 0, ...more });

/** A projection of the filters, with only what a view reads. */
const projection = (rich, apps = {}) => ({
	apps,
	rich: { by_date: {}, by_category: {}, by_hour: {}, ...rich }
});

/** The answer of a view, its drawing asked for: its sentences and its values. */
function answer(view, aggData, apps = []) {
	context._lastAggData = aggData;
	context.rankApps = (given) => (assert.equal(given, aggData), apps);
	const { draw, ...said } = context.screenAnswer(view);
	const texts = Object.fromEntries(Object.entries(said).map(([name, text]) => [name, read(text)]));
	if (!draw) return texts;
	const { draw: kind, chart, size } = draw('the size');
	const { points, format, axis, share, target, head, label, valuesLabel, ...more } = chart;
	assert.equal(valuesLabel.split(' ')[0], 'common.chart_values');
	if (kind === 'columns') assert.equal(size, 'the size');
	return {
		...texts,
		drawing: {
			kind,
			label: read(label),
			head: plain(head).map(read),
			points: plain(points).map(({ name, value }) => [read(name), value, read(format(value))]),
			...(axis && { axis: read(axis(1.5)) }),
			...(share && { share: read(share(0.254)) }),
			...(target && { target: plain(target) }),
			...plain(more)
		}
	};
}

const day = (hours, more) => ({ time_ms: hours * HOUR, ...more });

test('a view that does not exist is an error, one without data waits', () => {
	context._lastAggData = null;
	assert.equal(context.screenAnswer('days'), null);
	for (const view of ['other', undefined])
		assert.throws(() => context.screenAnswer(view), {
			message: `answers.js: no answer for the view ${view}`
		});
});

test('the days say the mean of a day and the type that takes the most', () => {
	const rich = {
		by_date: { '2026-03-02': day(3), '2026-03-01': day(1) },
		by_category: { Work: { time_ms: 3 * HOUR }, Play: { time_ms: HOUR } }
	};
	assert.deepEqual(answer('days', projection(rich), [app('Mail', 3), app('Web', 1)]), {
		title: 'ui_apps.answer.days duration=2 h 00',
		note: 'ui_apps.answer.days_note share=75 % type=Work',
		figure: '4 h 00',
		unit: 'ui_apps.answer.days_unit',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.answer.days_chart',
			head: ['ui_apps.col_day', 'ui_apps.col_duration'],
			points: [
				['1 mars', 1, '1 h 00'],
				['2 mars', 3, '3 h 00']
			],
			axis: '1,5 h',
			ordered: true
		}
	});
	assert.deepEqual(answer('days', projection(rich), []), NOTHING);
});

/** Hours of a day, by their number. */
const hours = (used) =>
	Object.fromEntries(
		Object.entries(used).map(([hour, minutes]) => [
			hour.padStart(2, '0'),
			{ time_ms: minutes * MINUTE }
		])
	);

test('one day alone is drawn hour by hour, from the first used to the last', () => {
	const rich = {
		by_date: { '2026-03-01': day(1) },
		by_category: { Work: { time_ms: HOUR } },
		by_hour: hours({ 9: 20, 11: 40 })
	};
	const { title, drawing } = answer('days', projection(rich), [app('Mail', 1)]);
	assert.equal(title, 'ui_apps.answer.one_day duration=1 h 00');
	assert.deepEqual(drawing, {
		kind: 'columns',
		label: 'ui_apps.answer.hours_chart',
		head: ['ui_typing.answer.hour', 'ui_apps.col_duration'],
		points: [
			['09 h', 20, '20 min'],
			['10 h', 0, '0 min'],
			['11 h', 40, '40 min']
		],
		axis: '1,5 min',
		ordered: true
	});
});

test('the busiest hour is the first of the longest, and the day turns at midnight', () => {
	const said = (used) => {
		const { title, figure, unit } = answer('hours', projection({ by_hour: hours(used) }));
		return [title, figure, unit];
	};
	const unit = 'ui_apps.answer.hours_unit';
	assert.deepEqual(said({ 9: 15, 14: 45 }), [
		'ui_apps.answer.hours hour=14 h next=15 h',
		'75 %',
		unit
	]);
	assert.deepEqual(said({ 9: 30, 14: 30 }), [
		'ui_apps.answer.hours hour=09 h next=10 h',
		'50 %',
		unit
	]);
	assert.deepEqual(said({ 23: 5 }), ['ui_apps.answer.hours hour=23 h next=00 h', '100 %', unit]);
	assert.deepEqual(
		answer('hours', projection({ by_hour: hours({ 0: 5, 23: 5 }) })).drawing.points.length,
		24
	);
	const brief = { by_hour: { '09': { time_ms: 1 } } };
	assert.equal(
		answer('hours', projection(brief)).drawing.points.length,
		1,
		'a millisecond is used'
	);
	assert.deepEqual(answer('hours', projection({ by_hour: hours({ 9: 0 }) })), NOTHING);
	assert.deepEqual(answer('hours', projection({})), NOTHING);
});

const split = (positive_ms, neutral_ms, negative_ms) => ({
	prod_split: { positive_ms, neutral_ms, negative_ms }
});

test('the focus is the share of the time marked productive', () => {
	const marked = [app('Mail', 1, { score: 1 }), app('Web', 1)];
	assert.deepEqual(answer('focus', projection(split(HOUR, 2 * HOUR, HOUR)), marked), {
		title: 'ui_apps.answer.focus share=25 %',
		figure: '1 h 00',
		unit: 'ui_apps.answer.focus_unit',
		drawing: {
			kind: 'donut',
			label: 'ui_apps.chart_prod_vs_dist',
			head: ['ui_apps.col_category', 'ui_apps.col_duration'],
			points: [
				['ui_apps.productive', HOUR, '1 h 00'],
				['ui_apps.neutral', 2 * HOUR, '2 h 00'],
				['ui_apps.distracting', HOUR, '1 h 00']
			],
			share: '25 %'
		}
	});
	assert.equal(
		answer('focus', projection(split(995, 5, 0)), marked).title,
		'ui_apps.answer.focus share=100 %'
	);
	assert.equal(
		answer('focus', projection(split(HOUR, 0, 0)), marked).title,
		'ui_apps.answer.focus share=100 %'
	);
	const names = (...times) =>
		answer('focus', projection(split(...times)), marked).drawing.points.map(([name]) =>
			name.slice(8)
		);
	assert.deepEqual(names(1, 0, 0), ['productive'], 'what has no time is no part');
	assert.deepEqual(names(0, HOUR, 0), ['neutral']);
	assert.deepEqual(names(0, 0, HOUR), ['distracting']);
	assert.deepEqual(answer('focus', projection(split(0, HOUR, 0)), [app('Mail', 1)]), {
		title: 'ui_apps.answer.focus_unmarked',
		note: 'ui_apps.answer.focus_how'
	});
	assert.deepEqual(answer('focus', projection(split(0, 0, 0)), marked), NOTHING);
});

test('the goal is read on the day chosen, beside at most thirty days before it', () => {
	const recorded = (count, minutes) =>
		Object.fromEntries(
			Array.from({ length: count }, (_, index) => [
				new Date(Date.UTC(2026, 0, 1 + index)).toJSON().slice(0, 10),
				{ Mail: { time: minutes(index) * MINUTE } }
			])
		);
	context._goalStore.daily_min = 60;
	set({ manifestData: recorded(3, (index) => 30 * (index + 1)), currentSelectedDate: '' });
	assert.deepEqual(answer('records', projection({})), {
		title: 'ui_apps.answer.goal_done duration=1 h 30',
		note: 'ui_apps.answer.goal_note',
		figure: '150 %',
		unit: 'ui_apps.answer.goal_unit day=3 janvier',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.answer.goal_chart',
			head: ['ui_apps.col_day', 'ui_apps.h2_active_time'],
			points: [
				['1 janv.', 0.5, '30 min'],
				['2 janv.', 1, '1 h 00'],
				['3 janv.', 1.5, '1 h 30']
			],
			axis: '1,5 h',
			ordered: true,
			target: { name: '', values: [1, 1, 1] }
		}
	});
	const chosen = (key) => {
		set({ currentSelectedDate: key });
		const { title, figure, drawing } = answer('records', projection({}));
		return [title, figure, drawing.points.length];
	};
	assert.deepEqual(chosen('2026-01-01'), ['ui_apps.answer.goal_left duration=30 min', '50 %', 1]);
	assert.deepEqual(chosen('2026-01-02'), ['ui_apps.answer.goal_done duration=1 h 00', '100 %', 2]);
	set({ manifestData: recorded(40, () => 1) });
	assert.equal(chosen('2026-02-09')[2], 30);
	assert.equal(chosen('2026-01-31')[2], 30);
	assert.equal(chosen('2026-01-29')[2], 29);
	// A goal over an hour sets the unit, even when no day reaches one.
	assert.equal(answer('records', projection({})).drawing.axis, '1,5 h');
	set({ manifestData: {} });
	assert.deepEqual(answer('records', projection({})), NOTHING);
});

test('the first application is named alone, unless another one is as near', () => {
	const apps = (...times) => times.map((time, index) => app(`App ${index + 1}`, time));
	assert.deepEqual(answer('apps', projection({}), apps(3, 1)), {
		title: 'ui_apps.answer.apps app=App 1 share=75 %',
		figure: '3 h 00',
		unit: 'ui_apps.kpi_in_app name=App 1',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.answer.apps_chart',
			head: ['ui_apps.col_app', 'ui_apps.col_duration'],
			points: [
				['App 1', 3, '3 h 00'],
				['App 2', 1, '1 h 00']
			],
			axis: '1,5 h',
			every: true
		}
	});
	const title = (...times) => answer('apps', projection({}), apps(...times)).title;
	assert.equal(title(51, 49), 'ui_apps.answer.apps app=App 1 share=51 %', 'two points apart');
	assert.equal(title(50.9, 49.1), 'ui_apps.answer.apps_near app=App 1 other=App 2');
	assert.equal(title(5), 'ui_apps.answer.apps app=App 1 share=100 %');
	const many = answer('apps', projection({}), apps(9, 8, 7, 6, 5, 4, 3, 2, 1));
	assert.equal(many.drawing.points.length, 8);
	assert.deepEqual(answer('apps', projection({}), []), NOTHING);
});

test('the application most typed in is ranked by its text, not by its time', () => {
	const apps = [app('Long', 9), app('Some', 1, { chars: 25 }), app('Most', 1, { chars: 75 })];
	assert.deepEqual(answer('typing', projection({}), apps), {
		title: 'ui_apps.answer.typing app=Most share=75 %',
		figure: '75',
		unit: 'ui_apps.answer.chars_in_app app=Most',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.answer.typing_chart',
			head: ['ui_apps.col_app', 'ui_apps.col_chars'],
			points: [
				['Most', 75, '75'],
				['Some', 25, '25']
			],
			every: true
		}
	});
	const many = Array.from({ length: 9 }, (_, index) => app(`App ${index}`, 1, { chars: 1 }));
	assert.equal(answer('typing', projection({}), many).drawing.points.length, 8);
	assert.deepEqual(answer('typing', projection({}), [app('Long', 9)]), NOTHING);
});

test('the window most typed in is named with its application', () => {
	const titles = (counts) => ({
		Mail: {
			win_titles: Object.fromEntries(counts.map((c, index) => [`Window ${index + 1}`, { c }]))
		}
	});
	assert.deepEqual(answer('windows', projection({}, titles([1, 3]))), {
		title: 'ui_apps.answer.windows share=75 %',
		note: 'Window 2 (Mail)',
		figure: '3',
		unit: 'ui_apps.answer.windows_unit',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.chart_top_windows',
			head: ['ui_apps.col_window', 'ui_apps.col_chars'],
			points: [
				['Window 2', 3, '3'],
				['Window 1', 1, '1']
			]
		}
	});
	assert.equal(
		answer('windows', projection({}, titles([1, 1, 1, 1, 1, 1, 1]))).drawing.points.length,
		6
	);
	assert.deepEqual(answer('windows', projection({}, titles([0]))), {
		title: 'ui_apps.empty_windows'
	});
});

test('the changes of application are drawn by day, or between which ones', () => {
	const apps = { Mail: { switches: { Web: 3, Chat: 1 } }, Web: {} };
	const rich = { time: { focus_ms: 2 * HOUR } };
	const one = { ...rich, by_date: { '2026-03-01': day(1, { switches: 4 }) } };
	assert.deepEqual(answer('switches', projection(one, apps)), {
		title: 'ui_apps.answer.switches duration=30 min',
		figure: '4',
		unit: 'ui_apps.answer.switches_unit',
		drawing: {
			kind: 'columns',
			label: 'ui_apps.chart_top_switch_pairs',
			head: ['ui_apps.col_from', 'ui_apps.col_switches'],
			points: [
				['Mail → Web', 3, '3'],
				['Mail → Chat', 1, '1']
			],
			ordered: false
		}
	});
	const two = {
		...rich,
		by_date: { '2026-03-01': day(1, { switches: '1' }), '2026-03-02': day(1, { switches: 3 }) }
	};
	const { drawing } = answer('switches', projection(two, apps));
	assert.deepEqual(drawing, {
		kind: 'columns',
		label: 'ui_apps.answer.switches_chart',
		head: ['ui_apps.col_day', 'ui_apps.col_switches'],
		points: [
			['1 mars', 1, '1'],
			['2 mars', 3, '3']
		],
		ordered: true
	});
	const many = Object.fromEntries('abcdefgh'.split('').map((name) => [name, 1]));
	assert.equal(
		answer('switches', projection(one, { Mail: { switches: many } })).drawing.points.length,
		6
	);
	assert.deepEqual(answer('switches', projection(one, { Mail: {} })), {
		title: 'ui_apps.empty_app_switches'
	});
});

test('the computer says how long it rested, against the time it was used', () => {
	const time = (focus_ms, passive_locked_ms, passive_sleep_ms) =>
		projection({ time: { focus_ms, passive_locked_ms, passive_sleep_ms, passive_count: 7 } });
	assert.deepEqual(answer('computer', time(HOUR, 2 * HOUR, 3 * HOUR)), {
		title: 'ui_apps.answer.computer duration=5 h 00',
		figure: '7',
		unit: 'ui_apps.answer.computer_unit',
		drawing: {
			kind: 'donut',
			label: 'ui_apps.answer.computer_chart',
			head: ['ui_apps.col_state', 'ui_apps.col_duration'],
			points: [
				['ui_apps.computer_used', HOUR, '1 h 00'],
				['ui_apps.computer_locked', 2 * HOUR, '2 h 00'],
				['ui_apps.computer_asleep', 3 * HOUR, '3 h 00']
			],
			share: '25 %'
		}
	});
	const awake = answer('computer', time(1, 0, 0));
	assert.equal(awake.title, 'ui_apps.answer.computer_awake');
	assert.equal(awake.drawing.points.length, 1);
	assert.equal(
		answer('computer', time(0, HOUR, 0)).drawing.points[0][0],
		'ui_apps.computer_locked'
	);
	assert.deepEqual(answer('computer', time(0, 0, 0)), NOTHING);
});
