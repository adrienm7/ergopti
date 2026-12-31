// tools/test/ui-pages/pages/metrics-answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Answers Of The Metrics Windows Test
 * DESCRIPTION:
 * The sentence, the figure and the drawing that open each view of the
 * screen-time and typing windows, from a projection given to the real pages.
 *
 * ROOT CAUSE ENCODED:
 * An answer is a claim about the reader's own data. With nothing recorded, with
 * two values as close as equal or with a single day, the plain sentence would be
 * false; each of these has its own words, and no figure is « NaN ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const {
	loadMetricsAppsPage,
	loadMetricsTypingPage
} = require('../../support/metrics-apps-page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-answers');
const HOUR = 3600000;
const MINUTE = 60000;
const plain = (value) => JSON.parse(JSON.stringify(value));

/**
 * A page whose sentences are their key and values, and whose drawings answer the
 * chart they were given.
 */
function readable({ context, elements }) {
	context._t = (key) => key;
	context.answer_fill = (key, values) => [key, ...Object.values(values)].join('|');
	const asIs = (chart) => chart;
	Object.assign(context.AnswerCharts, { columns: asIs, donut: asIs, line: asIs });
	const evaluate = (code) => vm.runInContext(code, context);
	/** An answer, its unbreakable spaces read as spaces. */
	const read = (answer) => ({
		...Object.fromEntries(
			['title', 'note', 'figure', 'unit'].map((part) => [
				part,
				answer[part]?.replace(/[\u00a0\u202f]/g, ' ')
			])
		),
		chart: answer.draw?.({})
	});
	return { context, elements, evaluate, read };
}

const values = ({ chart }) => plain(chart.points).map(({ value }) => value);
const names = ({ chart }) => plain(chart.points).map(({ name }) => name);

/** A projection that recorded nothing, then what a case gives. */
const projection = (rich = {}, apps = {}) => ({
	apps,
	rich: {
		by_date: {},
		by_hour: {},
		by_category: {},
		prod_split: { positive_ms: 0, neutral_ms: 0, negative_ms: 0 },
		time: { focus_ms: 0, passive_locked_ms: 0, passive_sleep_ms: 0, passive_count: 0 },
		...rich
	}
});
const screen = () => {
	const page = readable(loadMetricsAppsPage());
	const ask = (view, data) => {
		page.context._lastAggData = data;
		return page.read(page.context.screenAnswer(view));
	};
	return { ...page, ask };
};
const NOTHING = 'ui_typing.answer.nothing';

test('each view of the screen time says when nothing was recorded', () => {
	const { ask, context } = screen();
	for (const view of ['days', 'hours', 'focus', 'apps', 'typing', 'computer', 'records'])
		assert.equal(ask(view, projection()).title, NOTHING, view);
	assert.equal(ask('windows', projection()).title, 'ui_apps.empty_windows');
	assert.equal(ask('switches', projection()).title, 'ui_apps.empty_app_switches');
	context._lastAggData = null;
	assert.equal(context.screenAnswer('days'), null, 'nothing landed yet');
	assert.throws(() => context.screenAnswer('other'), /no answer for the view other/);
});

test('the time is told by day, and by hour when there is one day', () => {
	const { ask } = screen();
	const apps = { Mail: { time_ms: 4 * HOUR } };
	const rich = {
		by_category: { Work: { time_ms: 3 * HOUR }, Play: { time_ms: HOUR } },
		by_hour: { '09': { time_ms: HOUR }, 11: { time_ms: 3 * HOUR } },
		by_date: { '2026-03-01': { time_ms: HOUR }, '2026-03-02': { time_ms: 3 * HOUR } }
	};
	const several = ask('days', projection(rich, apps));
	assert.match(several.title, /^ui_apps\.answer\.days\|2 ?h/);
	assert.equal(several.note, 'ui_apps.answer.days_note|Work|75 %');
	assert.deepEqual(values(several), [1, 3]);
	const single = ask(
		'days',
		projection({ ...rich, by_date: { '2026-03-01': { time_ms: 4 * HOUR } } }, apps)
	);
	assert.match(single.title, /^ui_apps\.answer\.one_day\|4 ?h/);
	assert.deepEqual(values(single), [1, 0, 3], 'from the first hour used to the last');
});

test('the busiest hour is the greatest one, and the one after midnight follows 11 pm', () => {
	const { ask, context } = screen();
	const by_hour = { 22: { time_ms: HOUR / 4 }, 23: { time_ms: (3 * HOUR) / 4 } };
	const { title, figure } = ask('hours', projection({ by_hour }));
	const name = (hour) => context.hourName(hour).replace(/\u00a0/g, ' ');
	assert.equal(title, `ui_apps.answer.hours|${name(23)}|${name(0)}`);
	assert.equal(figure, '75 %');
	const falling = ask('hours', projection({ by_hour: { 10: by_hour[23], 11: by_hour[22] } }));
	assert.equal(falling.title, `ui_apps.answer.hours|${name(10)}|${name(11)}`);
});

test('the productive share needs an application that is marked', () => {
	const { ask, context } = screen();
	const split = { positive_ms: HOUR, neutral_ms: 3 * HOUR, negative_ms: 0 };
	const data = projection({ prod_split: split }, { Mail: { time_ms: HOUR } });
	context.getAppCategory = () => ({ type: 'Work', score: 0 });
	const unmarked = ask('focus', data);
	assert.equal(unmarked.title, 'ui_apps.answer.focus_unmarked');
	assert.equal(unmarked.chart, undefined);
	context.getAppCategory = () => ({ type: 'Work', score: 2 });
	const marked = ask('focus', data);
	assert.equal(marked.title, 'ui_apps.answer.focus|25 %');
	assert.deepEqual(names(marked), ['ui_apps.productive', 'ui_apps.neutral']);
	assert.equal(marked.chart.share(0.25).replace(/\s/g, ' '), '25 %');
});

test('the goal of the day is done or leaves its remainder', () => {
	const { ask, context, evaluate } = screen();
	context.__days = {
		'2026-03-01': { Mail: { time: 10 * MINUTE } },
		'2026-03-02': { Mail: { time: 90 * MINUTE } },
		'2026-03-03': { Mail: { time: 5 * MINUTE } }
	};
	evaluate("manifestData = __days; currentSelectedDate = '2026-03-01'");
	context._goalStore.daily_min = 60;
	const left = ask('records', projection());
	assert.equal(
		left.title,
		`ui_apps.answer.goal_left|${context.formatDuration(50 * MINUTE)}`.replace(/\s/g, ' ')
	);
	assert.equal(left.chart.points.length, 1, 'no day after the chosen one');
	evaluate("currentSelectedDate = '2026-03-02'");
	const done = ask('records', projection());
	assert.ok(done.title.startsWith('ui_apps.answer.goal_done|'));
	assert.equal(done.figure, '150 %');
	assert.equal(done.chart.points.length, 2);
	const [goal, same] = done.chart.target.values;
	assert.equal(goal, same);
	assert.ok(Math.abs(goal * 1.5 - done.chart.points[1].value) < 1e-9, 'the same scale for both');
});

test('two applications as close as equal are both named', () => {
	const { ask } = screen();
	const of = (...times) =>
		projection({}, Object.fromEntries(times.map((time, i) => [`App${i}`, { time_ms: time }])));
	assert.equal(ask('apps', of(51, 50)).title, 'ui_apps.answer.apps_near|App0|App1');
	assert.equal(ask('apps', of(75, 25)).title, 'ui_apps.answer.apps|App0|75 %');
	assert.equal(ask('apps', of(75)).title, 'ui_apps.answer.apps|App0|100 %');
});

test('the application and the window with the most text are named', () => {
	const { ask } = screen();
	const apps = {
		Web: { time_ms: 9, chars: 10, win_titles: { Search: { c: 10 } } },
		Mail: { time_ms: 1, chars: 30, win_titles: { Inbox: { c: 30 } } },
		Idle: { time_ms: 1, chars: 0 }
	};
	const typing = ask('typing', projection({}, apps));
	assert.equal(typing.title, 'ui_apps.answer.typing|Mail|75 %');
	assert.deepEqual(names(typing), ['Mail', 'Web']);
	const windows = ask('windows', projection({}, apps));
	assert.deepEqual(
		[windows.title, windows.note, windows.figure],
		['ui_apps.answer.windows|75 %', 'Inbox (Mail)', '30']
	);
});

test('the changes of application are drawn by day, or between which ones', () => {
	const { ask } = screen();
	const apps = {
		Mail: { time_ms: 1, switches: { Web: 3 } },
		Web: { time_ms: 1, switches: { Mail: 1 } }
	};
	const rich = (by_date) => ({ by_date, time: { focus_ms: 4 * MINUTE } });
	const daily = ask(
		'switches',
		projection(rich({ '2026-03-01': { switches: '3' }, '2026-03-02': { switches: 1 } }), apps)
	);
	assert.deepEqual(values(daily), [3, 1]);
	assert.equal(daily.chart.label, 'ui_apps.answer.switches_chart');
	assert.match(daily.title, /\|1 ?min/);
	const once = ask('switches', projection(rich({ '2026-03-01': { switches: 4 } }), apps));
	assert.deepEqual(names(once), ['Mail → Web', 'Web → Mail']);
	assert.equal(once.chart.label, 'ui_apps.chart_top_switch_pairs');
});

test('a computer that never rested is said to be awake', () => {
	const { ask } = screen();
	const time = (locked, asleep) =>
		projection({
			time: {
				focus_ms: HOUR,
				passive_locked_ms: locked,
				passive_sleep_ms: asleep,
				passive_count: 2
			}
		});
	const awake = ask('computer', time(0, 0));
	assert.equal(awake.title, 'ui_apps.answer.computer_awake');
	assert.deepEqual(names(awake), ['ui_apps.computer_used']);
	const rested = ask('computer', time(HOUR, HOUR));
	assert.match(rested.title, /^ui_apps\.answer\.computer\|2 ?h/);
	assert.deepEqual(values(rested), [HOUR, HOUR, HOUR]);
	assert.equal(rested.chart.share(0.5).replace(/\s/g, ' '), '50 %');
});

const TYPED = 'ui_typing.answer.';

/** The typing page over a state, its answers asked by view. */
function typing(state = {}) {
	const page = readable(loadMetricsTypingPage());
	const { context, evaluate, read } = page;
	const set = (more) => {
		context.__state = more;
		evaluate('Object.assign(app_state, __state)');
	};
	set({ data: {}, time_series: {}, hourly_series: {}, ...state });
	return { ...page, set, ask: (view) => read(context.typing_answer(view)) };
}

/** Days from the first of March, one per given entry. */
const daysOf = (...days) =>
	Object.fromEntries(days.map((day, i) => [`2026-03-${String(i + 1).padStart(2, '0')}`, day]));

test('each view of the typing says when nothing was recorded', () => {
	const { ask, context, evaluate, set } = typing({ sfb_share: null, rendered_list: [] });
	evaluate("metrics_manifest = {}; document.getElementById('wellness_val').textContent = ''");
	const views = ['overview', 'records', 'speed', 'errors', 'sessions', 'keyboard', 'words'];
	views.push('load', 'sequences', 'health', 'gains', 'hotstrings', 'ai', 'tables', 'store');
	set({ hourly_series: { 9: { c: 0 }, 10: {} } });
	for (const view of [...views, 'rhythm']) assert.equal(ask(view).title, `${TYPED}nothing`, view);
	assert.throws(() => context.typing_answer('other'), /no answer for the view other/);
	set({ time_series: null });
	assert.equal(context.typing_answer('overview'), null);
	set({ data: null, time_series: {} });
	assert.equal(context.typing_answer('overview'), null);
});

test('the speed tells a trend only when it changed for good', () => {
	const { ask, context, set } = typing({ average_wpm: 42 });
	context.day_speed = (day) => day.speed;
	const speeds = (...all) => set({ time_series: daysOf(...all.map((speed) => ({ speed }))) });
	speeds(20, 21, 22, 23, 24, 60);
	const trend = ask('overview');
	assert.equal(trend.title, `${TYPED}speed_trend|21|42`);
	assert.equal(trend.note, `${TYPED}trend_note`);
	speeds(20, 60, 20, 60, 20, 60);
	const steady = ask('overview');
	assert.deepEqual([steady.title, steady.note], [`${TYPED}speed_steady|42`, '']);
	assert.equal(steady.chart.format(41.25).replace('.', ','), '41,3');
	assert.equal(steady.figure.replace('.', ','), '42,0');
});

test('the speed by application names one, or two as fast', () => {
	const { ask, evaluate, context } = typing({ average_wpm: 42 });
	context.day_speed = () => null;
	const speeds = (...all) => {
		context.__apps = all.map((cpm, i) => ({ name: `App${i}`, cpm }));
		evaluate('_apps_data = __apps');
		return ask('speed');
	};
	assert.equal(speeds(100, 0, 200).title, `${TYPED}speed_app|App2`);
	assert.equal(speeds(200, 196).title, `${TYPED}speed_near|App0|App1`);
	const { chart } = speeds(200, 300);
	assert.deepEqual(
		[chart.format(40.04), chart.axis(40.4)].map((text) => text.replace('.', ',')),
		['40,0', '40']
	);
	assert.equal(speeds(100).title, `${TYPED}nothing`, 'one application has nothing to compare');
});

test('the errors are the mean of the days, by what each typed', () => {
	const { ask, context, set } = typing();
	context.day_precision = (day) => day.share;
	const shares = (...all) =>
		set({
			time_series: daysOf(...all.map(([share, daily_chars]) => ({ share, daily_chars })))
		});
	shares([90, 100], [null, 5000], [100, 300]);
	const few = ask('errors');
	assert.equal(
		few.title.replace('.', ',').replace(`ui_typing,answer.`, TYPED),
		`${TYPED}errors|2,5`
	);
	assert.equal(few.note, '');
	shares(...[90, 91, 92, 93, 94, 99].map((share) => [share, 100]));
	assert.match(ask('errors').note, /errors_trend\|9[.,]5\|3[.,]5$/);
});

test('the best day, and the best hour with the hours used around it', () => {
	const { ask, set } = typing({
		time_series: daysOf({ raw_chars: 5 }, { raw_chars: 0 }, { raw_chars: 9 }, { raw_chars: 7 })
	});
	const records = ask('records');
	assert.match(records.title, /records\|3 mars$/);
	assert.deepEqual(values(records), [5, 9, 7]);
	set({ hourly_series: { 8: {}, 9: { c: 30 }, 10: { c: 0 }, 11: { c: 10 }, 12: { c: 0 } } });
	const rhythm = ask('rhythm');
	assert.equal(rhythm.figure, '75 %');
	assert.deepEqual(values(rhythm), [30, 0, 10]);
});

/** The filtered applications the typing page goes through. */
const through = (context, apps) => {
	context._foreach_filtered_app = (each) => apps.forEach(([name, app]) => each(app, 'day', name));
};

test('the sessions are counted by application, their mean over all', () => {
	const { ask, context } = typing();
	through(context, [
		['Mail', { session_count_total: 2, session_total_active_ms: 6 * MINUTE }],
		['Mail', { session_count_total: 1 }],
		['Web', { session_total_active_ms: 3 * MINUTE }],
		['Chat', { session_count_total: 6, session_total_active_ms: 0 }]
	]);
	const sessions = ask('sessions');
	assert.equal(
		sessions.title,
		`${TYPED}sessions|${context.duration_text(MINUTE)}`.replace(/\s/g, ' ')
	);
	assert.deepEqual(
		[names(sessions), values(sessions)],
		[
			['Chat', 'Mail'],
			[6, 3]
		]
	);
});

test('the most typed letter and word leave out signs and what has no count', () => {
	const { ask } = typing({
		data: {
			c: { a: { count: 1 }, e: { count: 3 }, ' ': { count: 90 }, ab: { count: 80 }, z: {} },
			w: { le: { count: 3 }, 42: { count: 9 }, un: { count: 1 } }
		}
	});
	const letter = ask('keyboard');
	assert.deepEqual([letter.title, letter.figure[0]], [`${TYPED}keyboard|e`, '7']);
	assert.deepEqual(names(letter), ['e', 'a']);
	assert.deepEqual(names(ask('words')), ['le', 'un']);
});

test('the head of the chosen table is named by its key', () => {
	const { ask, set, elements, context } = typing();
	context.key_tokens = (key) => (key.includes('[') ? key.match(/\[\w+\]|./g) : [...key]);
	for (const tab of ['c', 'bg', 'kc'])
		elements.set(`tab_${tab}`, { dataset: { i18n: `title_${tab}` } });
	const first = (current_tab, ...rows) => {
		set({ current_tab, rendered_list: rows.map(([key, count]) => ({ key, count })) });
		return ask('tables');
	};
	const space = first('c', ['a', 1], [' ', 3], ['b', 0]);
	assert.equal(space.title, `${TYPED}tables|key_name.space`);
	assert.deepEqual([space.unit, space.figure[0]], [`${TYPED}tables_unit|title_c`, '7']);
	assert.deepEqual(values(space), [3, 1]);
	assert.equal(first('bg', ['e d', 1]).title, `${TYPED}tables|e␣d`);
	context.keycode_layout = { 0: 'q' };
	assert.equal(first('kc', ['0', 1]).title, `${TYPED}tables|q`);
	assert.equal(first('kc', ['99', 1]).title, `${TYPED}tables|99`);
});

test('the finger that types the most is set against an even share', () => {
	const { ask, evaluate } = typing();
	evaluate(
		"_dist_data = [{ finger: 'r_idx', usage_pct: 30 }, { finger: 'l_mid', usage_pct: 50 }, { finger: 'thumb', usage_pct: 20 }]"
	);
	const load = ask('load');
	assert.deepEqual(values(load), [0, 0, 0, 30, 0, 50, 0, 0]);
	assert.equal(load.title, `${TYPED}load|${names(load)[5]}`);
	assert.deepEqual(plain(load.chart.target.values), Array(8).fill(10), 'the thumbs are left out');
	assert.equal(load.chart.axis(12.5).replace(/\s/g, ' '), '13 %');
});

test('the pairs of one finger are listed, or only their share given', () => {
	const { ask, evaluate } = typing({ sfb_share: 1.5 });
	evaluate("_sfb_data = [{ pair: 'ed', count: 1 }, { pair: 'un', count: 4 }]");
	const some = ask('sequences');
	assert.equal(some.note, `${TYPED}sequences_note|un`);
	assert.deepEqual(names(some), ['un', 'ed']);
	evaluate('_sfb_data = []');
	const none = ask('sequences');
	assert.deepEqual([none.note, none.chart], ['', undefined]);
	assert.match(none.title, /sequences\|1[.,]5$/);
});

test('the longest streaks are the greatest of any application', () => {
	const { ask, context, elements } = typing();
	elements.get('wellness_val').textContent = ' Fine ';
	through(context, [
		['Mail', { same_finger_streak_max: 2, same_hand_streak_max: 9 }],
		['Web', { same_finger_streak_max: 4 }],
		['Chat', {}]
	]);
	const health = ask('health');
	assert.equal(health.title, `${TYPED}health|Fine`);
	assert.deepEqual(values(health), [4, 9]);
	assert.deepEqual(plain(health.chart.target.values), [6, 12]);
});

test('what was saved leaves out what triggered it, and never goes under zero', () => {
	const { ask, elements } = typing({
		time_series: daysOf(
			{ chars: 60, hs_chars: 10, hs_input_chars: 4, llm_chars: 8, llm_input_chars: 2 },
			{ chars: 40, hs_chars: 1, hs_input_chars: 5 },
			{ chars: 0, llm_chars: 3 }
		)
	});
	elements.get('roi_time_saved').textContent = ' 5 min ';
	const gains = ask('gains');
	assert.equal(gains.title, `${TYPED}gains|5 min`);
	assert.deepEqual(values(gains), [12, 0, 3]);
	assert.match(gains.figure, /^15/);
});

test('the share of one source is over the whole text', () => {
	const { ask, elements } = typing({
		time_series: daysOf(
			{ chars: 100, hs_chars: 10, llm_chars: 0 },
			{ chars: 0, hs_chars: 0, llm_chars: 0 },
			{ chars: 300, hs_chars: 90, llm_chars: 0 }
		)
	});
	elements.get('hs_val').textContent = '7 ui_typing.unit_activations';
	const shortcuts = ask('hotstrings');
	assert.match(shortcuts.title, /hs\|25/);
	assert.equal(shortcuts.figure, '7');
	assert.deepEqual(values(shortcuts), [10, 30], 'a day without text has no share');
	assert.equal(ask('ai').title, `${TYPED}nothing`);
});

test('the store counts the days of each month', () => {
	const { ask, context } = typing();
	context.metrics_manifest = {
		'2026-02-01': {},
		'2025-12-31': {},
		'2026-02-03': {},
		_system: {}
	};
	const store = ask('store');
	assert.match(store.title, /store\|décembre 2025$/);
	assert.deepEqual([store.figure, values(store)], ['3', [1, 2]]);
});

test('the overview leads to three views, a figure only where there is one', () => {
	const { context, elements, evaluate } = typing({ sfb_share: null });
	const list = elements.get('answer_leads');
	context.typing_answer = (view) =>
		view === 'errors' ? { title: '<b>', figure: '9', unit: 'u' } : { title: 'none' };
	context.show_typing_view = undefined;
	context.render_answer_leads();
	assert.equal(list.innerHTML, '', 'no view to open yet');
	context.show_typing_view = () => {};
	context.render_answer_leads();
	const items = list.innerHTML.split('</li>').slice(0, -1);
	assert.equal(items.length, 3);
	assert.ok(items[0].includes('<strong>9</strong> u<small>&lt;b&gt;</small>'), items[0]);
	assert.ok(!items[1].includes('<strong>'));
	let written = 0;
	const text = list.innerHTML;
	const kept = {
		get innerHTML() {
			return text;
		},
		set innerHTML(_) {
			written += 1;
		}
	};
	elements.set('answer_leads', kept);
	context.render_answer_leads();
	assert.equal(written, 0, 'the same words are not written again');
	elements.delete('answer_leads');
	evaluate('render_answer_leads()');
});

run();
