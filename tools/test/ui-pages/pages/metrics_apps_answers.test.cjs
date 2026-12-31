// tools/test/ui-pages/pages/metrics_apps_answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Whole Answers Of The Screen-Time Window Test
 * DESCRIPTION:
 * Each view of the screen time opens on a sentence, a figure and a drawing:
 * every word, head and column of them, from data small enough to count by hand.
 *
 * ROOT CAUSE ENCODED:
 * Two applications two points apart, a goal met to the minute and the hour
 * before midnight are where a true sentence becomes a false one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadMetricsAppsPage } = require('../../support/metrics-apps-page.cjs');
const { readAnswers } = require('../support/metrics_answers_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-answers');
// Joined: a prefix written whole would read as a use of every text under it.
const U = ['ui_apps', ''].join('.');
const A = ['ui_apps', 'answer', ''].join('.');
const MINUTE = 60000;
const HOUR = 60 * MINUTE;

/** The screen-time page; ask(view, rich, apps) reads a whole answer. */
function screen() {
	const page = loadMetricsAppsPage();
	const reader = readAnswers(page);
	const ask = (view, rich = {}, apps = {}) => {
		page.context._lastAggData = {
			apps,
			rich: {
				by_date: {},
				by_hour: {},
				by_category: {},
				prod_split: { positive_ms: 0, neutral_ms: 0, negative_ms: 0 },
				time: { focus_ms: 0, passive_locked_ms: 0, passive_sleep_ms: 0, passive_count: 0 },
				...rich
			}
		};
		return reader.whole(page.context.screenAnswer(view));
	};
	/** What an answer says and draws, without what writes its values. */
	const told = (...asked) => {
		const { writes, ...answer } = ask(...asked);
		return answer;
	};
	return { ...page, ...reader, ask, told };
}
const upTo = (count) => Array.from({ length: count }, (_, at) => at);

const time = (time_ms) => ({ time_ms });
const HOURS = { 22: time(HOUR), 23: time(3 * HOUR), '09': time(0) };
const hourChart = {
	label: `${A}hours_chart`,
	head: ['ui_typing.answer.hour', `${U}col_duration`],
	ordered: true
};

test('the days, then one alone by its hours', () => {
	const { ask, told, spaced } = screen();
	const apps = { Mail: time(4 * HOUR) };
	const rich = {
		by_category: { Play: time(HOUR), Work: time(3 * HOUR) },
		by_hour: HOURS,
		by_date: { '2026-03-01': time(HOUR), '2026-03-02': time(3 * HOUR) }
	};
	const days = {
		title: `${A}days|2 h 00`,
		note: `${A}days_note|Work|75 %`,
		figure: '4 h 00',
		unit: `${A}days_unit`,
		points: [
			['1 mars', 1],
			['2 mars', 3]
		],
		chart: { label: `${A}days_chart`, head: [`${U}col_day`, `${U}col_duration`], ordered: true }
	};
	assert.deepEqual(told('days', rich, apps), days);
	const { format, axis } = ask('days', rich, apps).writes;
	assert.deepEqual([spaced(format(1.5)), spaced(axis(1.5))], ['1 h 30', '1,5 h']);
	assert.deepEqual(told('days', { ...rich, by_date: { '2026-03-01': time(4 * HOUR) } }, apps), {
		...days,
		title: `${A}one_day|4 h 00`,
		points: [
			['22 h', 1],
			['23 h', 3]
		],
		chart: hourChart
	});
});

test('the hour used the most, the first of two alike', () => {
	const { told } = screen();
	assert.deepEqual(told('hours', { by_hour: HOURS }), {
		title: `${A}hours|23 h|00 h`,
		figure: '75 %',
		unit: `${A}hours_unit`,
		points: [
			['22 h', 1],
			['23 h', 3]
		],
		chart: hourChart
	});
	const alike = { '08': time(1), '09': time(2), 10: time(2) };
	assert.equal(told('hours', { by_hour: alike }).title, `${A}hours|09 h|10 h`);
	assert.equal(told('hours', { by_hour: { '08': time(1) } }).points.length, 1, 'one is enough');
});

test('the productive share, once an application is marked', () => {
	const { ask, told, context, spaced } = screen();
	const split = { positive_ms: 3 * HOUR, neutral_ms: HOUR / 2, negative_ms: HOUR / 2 };
	const apps = { Mail: time(HOUR), Web: time(HOUR) };
	context.getAppCategory = (name) => ({ type: 'Work', score: name === 'Mail' ? 1 : 0 });
	assert.deepEqual(told('focus', { prod_split: split }, apps), {
		title: `${A}focus|75 %`,
		figure: '3 h 00',
		unit: `${A}focus_unit`,
		points: [
			[`${U}productive`, 3 * HOUR],
			[`${U}neutral`, HOUR / 2],
			[`${U}distracting`, HOUR / 2]
		],
		chart: { label: `${U}chart_prod_vs_dist`, head: [`${U}col_category`, `${U}col_duration`] }
	});
	const { format, share } = ask('focus', { prod_split: split }, apps).writes;
	assert.deepEqual([spaced(format(HOUR)), spaced(share(0.75))], ['1 h 00', '75 %']);
	const one = (part) => told('focus', { prod_split: { ...split, ...part } }, apps).points.length;
	assert.equal(
		one({ positive_ms: 0, neutral_ms: 0, negative_ms: 1 }),
		1,
		'a part without time is no part'
	);
	context.getAppCategory = () => ({ type: 'Work', score: 0 });
	assert.deepEqual(told('focus', { prod_split: split }, apps), {
		title: `${A}focus_unmarked`,
		note: `${A}focus_how`
	});
});

test('the goal of the day, met to the minute', () => {
	const { told, context, evaluate } = screen();
	const start = Date.UTC(2026, 0, 1);
	const keys = upTo(40).map((at) => new Date(start + at * 24 * HOUR).toJSON().slice(0, 10));
	context.__days = Object.fromEntries(keys.map((key) => [key, { Mail: { time: 30 * MINUTE } }]));
	context.__days[keys[35]].Mail.time = 60 * MINUTE;
	const on = (at) => {
		evaluate(`manifestData = __days; currentSelectedDate = '${keys[at]}'`);
		return told('records');
	};
	context._goalStore.daily_min = 60;
	const met = on(35);
	assert.deepEqual(
		[met.title, met.note, met.figure, met.unit],
		[`${A}goal_done|1 h 00`, `${A}goal_note`, '100 %', `${A}goal_unit|5 février`]
	);
	assert.equal(met.points.length, 30, 'the last thirty days');
	assert.deepEqual([met.points[0][1], met.points.at(-1)], [0.5, ['5 févr.', 1]]);
	assert.deepEqual(met.chart, {
		label: `${A}goal_chart`,
		head: [`${U}col_day`, `${U}h2_active_time`],
		ordered: true,
		target: { name: '', values: Array(30).fill(1) }
	});
	const left = on(1);
	assert.deepEqual([left.title, left.figure], [`${A}goal_left|30 min`, '50 %']);
	assert.deepEqual(left.points, [
		['1 janv.', 0.5],
		['2 janv.', 0.5]
	]);
	context._goalStore.daily_min = 90;
	assert.equal(on(35).title, `${A}goal_left|30 min`);
});

test('the application used the most, two points apart from the next', () => {
	const { told } = screen();
	const of = (...times) => Object.fromEntries(times.map((ms, at) => [`App${at}`, time(ms * HOUR)]));
	assert.deepEqual(told('apps', {}, of(51, 49)), {
		title: `${A}apps|App0|51 %`,
		figure: '51 h 00',
		unit: `${U}kpi_in_app|App0`,
		points: [
			['App0', 51],
			['App1', 49]
		],
		chart: { label: `${A}apps_chart`, head: [`${U}col_app`, `${U}col_duration`], every: true }
	});
	assert.equal(told('apps', {}, of(101, 99)).title, `${A}apps_near|App0|App1`);
	assert.equal(told('apps', {}, of(...upTo(10).map((at) => 50 - 3 * at))).points.length, 8);
});

test('the application typed in the most', () => {
	const { told } = screen();
	const of = (...counts) =>
		Object.fromEntries(counts.map((chars, at) => [`App${at}`, { time_ms: 1, chars }]));
	assert.deepEqual(told('typing', {}, of(1, 3, 0)), {
		title: `${A}typing|App1|75 %`,
		figure: '3',
		unit: `${A}chars_in_app|App1`,
		points: [
			['App1', 3],
			['App0', 1]
		],
		chart: { label: `${A}typing_chart`, head: [`${U}col_app`, `${U}col_chars`], every: true }
	});
	assert.equal(told('typing', {}, of(...upTo(10).map((at) => at + 1))).points.length, 8);
});

test('the window typed in the most', () => {
	const { told } = screen();
	const titles = (...counts) => Object.fromEntries(counts.map((c, at) => [`Window ${at}`, { c }]));
	assert.deepEqual(told('windows', {}, { Mail: { time_ms: 1, win_titles: titles(1, 3) } }), {
		title: `${A}windows|75 %`,
		note: 'Window 1 (Mail)',
		figure: '3',
		unit: `${A}windows_unit`,
		points: [
			['Window 1', 3],
			['Window 0', 1]
		],
		chart: { label: `${U}chart_top_windows`, head: [`${U}col_window`, `${U}col_chars`] }
	});
	const many = { Mail: { time_ms: 1, win_titles: titles(1, 2, 3, 4, 5, 6, 7, 8) } };
	assert.equal(told('windows', {}, many).points.length, 6);
});

test('the changes of application, by day or by pair', () => {
	const { told } = screen();
	const apps = {
		Mail: { time_ms: 1, switches: { Web: 3 } },
		Web: { time_ms: 1, switches: { Mail: 1 } }
	};
	const over = (by_date) => ({ by_date, time: { focus_ms: 8 * MINUTE } });
	const words = { title: `${A}switches|2 min`, figure: '4', unit: `${A}switches_unit` };
	assert.deepEqual(
		told('switches', over({ '2026-03-01': { switches: 3 }, '2026-03-02': { switches: 1 } }), apps),
		{
			...words,
			points: [
				['1 mars', 3],
				['2 mars', 1]
			],
			chart: {
				label: `${A}switches_chart`,
				head: [`${U}col_day`, `${U}col_switches`],
				ordered: true
			}
		}
	);
	assert.deepEqual(told('switches', over({ '2026-03-01': { switches: 4 } }), apps), {
		...words,
		points: [
			['Mail → Web', 3],
			['Web → Mail', 1]
		],
		chart: {
			label: `${U}chart_top_switch_pairs`,
			head: [`${U}col_from`, `${U}col_switches`],
			ordered: false
		}
	});
	const many = { Mail: { switches: Object.fromEntries(upTo(9).map((at) => [`App${at}`, 1])) } };
	assert.equal(told('switches', over({}), many).points.length, 6);
});

test('the rest of the computer, asleep or locked alone', () => {
	const { ask, told, spaced } = screen();
	const of = (focus_ms, passive_locked_ms, passive_sleep_ms) => ({
		time: { focus_ms, passive_locked_ms, passive_sleep_ms, passive_count: 7 }
	});
	assert.deepEqual(told('computer', of(HOUR, 2 * HOUR, 3 * HOUR)), {
		title: `${A}computer|5 h 00`,
		figure: '7',
		unit: `${A}computer_unit`,
		points: [
			[`${U}computer_used`, HOUR],
			[`${U}computer_locked`, 2 * HOUR],
			[`${U}computer_asleep`, 3 * HOUR]
		],
		chart: { label: `${A}computer_chart`, head: [`${U}col_state`, `${U}col_duration`] }
	});
	const { format, share } = ask('computer', of(HOUR, 0, 0)).writes;
	assert.deepEqual([spaced(format(HOUR)), spaced(share(0.5))], ['1 h 00', '50 %']);
	assert.deepEqual(told('computer', of(0, 1, 0)).points, [[`${U}computer_locked`, 1]]);
	assert.deepEqual(told('computer', of(0, 0, 0)), { title: 'ui_typing.answer.nothing' });
	assert.equal(told('computer', of(1, 0, 0)).title, `${A}computer_awake`);
});

run();
