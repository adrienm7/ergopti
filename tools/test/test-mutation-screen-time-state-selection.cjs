/**
 * tools/test/test-mutation-screen-time-state-selection.cjs
 * ==============================================================================
 * MODULE: Screen-Time Selection Rules
 * DESCRIPTION:
 * Runs the real apps page on small manifests and states which days, types and
 * hours a period, a weekday or a type filter admits, and which record wins.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** A loaded page answering for one manifest; `set` runs statements in it. */
function selection(manifest, set = '') {
	const { context } = loadMetricsAppsPage();
	const run = (code) => vm.runInContext(code, context);
	context.fixture = JSON.stringify(manifest);
	run(`manifestData = JSON.parse(fixture); ${set}`);
	return { context, run, data: () => structuredClone(run('getAggregatedData()')) };
}
const figures = (manifest, set) => selection(manifest, set).data();
const app = (ms, more = {}) => ({ app_time_ms: ms, ...more });
const days = (manifest, set) => Object.keys(figures(manifest, set).rich.by_date).sort();

// The anchor is 2026-12-21; each key sits at a boundary of one period.
const SPREAD = Object.fromEntries(
	[
		'2025-12-21',
		'2025-12-22',
		'2026-11-21',
		'2026-11-22',
		'2026-12-14',
		'2026-12-15',
		'2026-12-20',
		'2026-12-21'
	].map((key) => [key, { A: app(1000) }])
);
const between = (first) => Object.keys(SPREAD).filter((key) => key >= first);

assert.deepEqual(days(SPREAD, 'currentPeriod = "day"'), ['2026-12-21']);
assert.deepEqual(days(SPREAD, 'currentPeriod = "week"'), between('2026-12-15'));
assert.deepEqual(days(SPREAD, 'currentPeriod = "month"'), between('2026-11-22'));
assert.deepEqual(days(SPREAD, 'currentPeriod = "year"'), between('2025-12-22'));
assert.deepEqual(days(SPREAD, 'currentPeriod = "all"'), between(''));
assert.deepEqual(
	days(SPREAD, 'currentPeriod = "week"; currentSelectedDate = "2026-12-20"'),
	['2026-12-14', '2026-12-15', '2026-12-20'],
	'the selected day anchors the period: later days are left out'
);
assert.deepEqual(
	days(SPREAD, 'currentPeriod = "all"; currentSelectedDate = "2026-12-14"'),
	between('')
);
console.log('ok each period keeps its days, the selected one included');

assert.deepEqual(days(SPREAD, 'currentPeriod = "week"; currentWeekdayFilter = new Set([0])'), [
	'2026-12-21'
]);
assert.deepEqual(days(SPREAD, 'currentPeriod = "week"; currentWeekdayFilter = new Set([6])'), [
	'2026-12-20'
]);
const none = figures(SPREAD, 'currentWeekdayFilter = new Set()');
assert.deepEqual(none.rich.date_range, { start: null, end: null, days: 0 });
assert.equal(none.rich.timeline_day.date, null);
assert.deepEqual(none.apps, {});

const empty = figures({ 'not a day': { A: app(5) } });
assert.deepEqual(empty.rich.date_range, { start: null, end: null, days: 0 });
assert.deepEqual(empty.apps, {});
assert.equal(empty.rich.sessions.longest_app, null);
assert.equal(empty.rich.sessions.longest_ms, 0);
assert.deepEqual(empty.timeline, {});
console.log('ok a selection with no day is empty, not broken');

const PAIR = { '2026-12-20': { A: app(1) }, '2026-12-21': { A: app(2) } };
const timelineDay = (set) => figures(PAIR, set).rich.timeline_day.date;
assert.equal(timelineDay('currentSelectedDate = "2026-12-20"'), '2026-12-20');
assert.equal(timelineDay('currentSelectedDate = "2026-12-21"'), '2026-12-21');
assert.equal(
	timelineDay('currentSelectedDate = "2026-12-20"; currentPeriod = "all"'),
	'2026-12-20'
);
assert.equal(
	timelineDay('currentSelectedDate = "2026-12-21"; currentWeekdayFilter = new Set([6])'),
	'2026-12-20',
	'a filtered-out selection falls back to the newest admitted day'
);
console.log('ok the day drawn hour by hour is the selected one, else the newest');

const HOURS = {
	'2026-12-21': {
		A: app(100000, {
			awake_ms: 50000,
			hourly: { '08': { time_ms: 40000, c: 1 }, '09': { c: 3 }, 10: {}, 11: { time_ms: 0, c: 0 } }
		}),
		B: app(1000, { hourly: { '08': { time_ms: 700 } } }),
		C: app(2000),
		D: { hourly: { '08': { time_ms: 500, c: 2 }, 12: { c: 9 } } }
	}
};
const byHour = figures(HOURS, 'currentPeriod = "day"');
assert.deepEqual(byHour.timeline, {
	'08': { Général: 20000 + 700 + 500 },
	'09': { Général: (3 / 4) * 50000 },
	10: { Général: 0 },
	11: { Général: 0 },
	// D has no screen time to share out, so its hour of characters stays at zero.
	12: { Général: 0 }
});
assert.deepEqual(byHour.rich.by_hour['09'], { time_ms: 37500, chars: 3, score_x_ms: 0 });
assert.deepEqual(byHour.apps.A.modal_hourly['09'], { time_ms: 37500, chars: 3 });
assert.deepEqual(byHour.apps.D.modal_hourly[12], { time_ms: 0, chars: 9 });
assert.deepEqual(byHour.rich.by_hour[12], { time_ms: 0, chars: 9, score_x_ms: 0 });
const weekly = figures(HOURS, 'currentPeriod = "week"');
assert.deepEqual(weekly.timeline, { '2026-12-21': { Général: 50000 + 1000 + 2000 } });
console.log('ok a day is drawn by hour, sharing out an application with no hourly time');

const awake = figures(HOURS, 'currentCountAwake = true; currentPeriod = "day"');
assert.equal(awake.apps.A.time_ms, 100000);
assert.equal(awake.rich.by_hour['08'].time_ms, 40000 + 700 + 500);
assert.equal(awake.timeline['09'].Général, 75000);
const over = figures({ '2026-12-21': { A: app(1000, { awake_ms: 3000 }) } });
assert.equal(over.apps.A.time_ms, 0, 'time kept awake never makes a negative screen time');
const hoursOnly = figures({ '2026-12-21': { A: { hourly: { '08': { time_ms: 500 } } } } });
assert.equal(hoursOnly.apps.A.modal_hourly['08'].time_ms, 500);
console.log('ok keep-awake time counts only when asked, and never below zero');

const TYPED = {
	'2026-12-21': {
		A: app(10, { category: 'Games' }),
		B: app(20, { category: 'Games' }),
		C: app(30),
		'~_system': app(40),
		'~~tilde': app(50)
	}
};
const types = '{ B: { type: "Atelier", score: 3 }, C: null, _system: { type: "Atelier" } }';
const kept = (filter) => {
	const data = figures(
		TYPED,
		`userCategories = ${types}; currentCategoryFilter = new Set(${filter})`
	);
	return Object.keys(data.apps);
};
assert.deepEqual(kept('["Atelier"]'), ['B', '_system']);
assert.deepEqual(kept('["Jeux"]'), ['A']);
assert.deepEqual(kept('["Général"]'), ['C', '~tilde']);
console.log('ok the type filter follows the user types, then the native ones');

const { run } = selection({}, `userCategories = ${types}`);
const category = (name, native) =>
	structuredClone(run(`getAppCategory(${JSON.stringify(name)}, ${JSON.stringify(native)})`));
assert.deepEqual(category('B', 'Games'), { type: 'Atelier', score: 3 });
assert.deepEqual(category('A', 'Games'), { type: 'Jeux', score: 0 });
assert.deepEqual(category('C', 'Developer tools'), { type: 'Développement', score: 0 });
assert.deepEqual(category('C', undefined), { type: 'Général', score: 0 });
assert.deepEqual(category('toString', 'Games'), { type: 'Jeux', score: 0 });
console.log('ok a type given by the user wins over the native one');

// Records: the larger value wins whatever the order, a tie keeps the first.
const records = (ms) => ({
	session_longest_ms: ms,
	session_longest_chars: ms,
	burst_max_cpm: ms,
	burst_max_chars: ms,
	cascade_max_len: ms,
	same_finger_streak_max: ms,
	same_hand_streak_max: ms
});
const rising = figures({
	'2026-12-21': { A: records(1), B: records(2), C: records(2) },
	'2026-12-20': { A: records(3) }
});
assert.equal(rising.rich.sessions.longest_ms, 3);
assert.equal(rising.rich.sessions.longest_app, 'A');
assert.equal(rising.rich.sessions.longest_chars, 3);
assert.equal(rising.rich.bursts.max_cpm, 3);
assert.equal(rising.rich.bursts.max_chars, 3);
assert.equal(rising.rich.typing.cascade_max_len, 3);
assert.deepEqual(rising.rich.ergonomics, { same_finger_streak_max: 3, same_hand_streak_max: 3 });
for (const key of [
	'session_longest_ms',
	'session_longest_chars',
	'burst_max_cpm',
	'same_finger_streak_max'
])
	assert.equal(rising.apps.A[key], 3, key);
const tie = figures({ '2026-12-21': { B: records(2), C: records(2) } });
assert.equal(tie.rich.sessions.longest_app, 'B');
const zero = figures({ '2026-12-21': { B: records(0) } });
assert.equal(zero.rich.sessions.longest_app, null);
assert.deepEqual(zero.rich.sessions.rows, [], 'a day without a session makes no session row');
console.log('ok a record is the largest value, the first application on a tie');

const typed = (first, last) => ({ first_typed_min: first, last_typed_min: last });
const bounds = (manifest) => {
	const { rich, apps } = figures(manifest);
	return { apps, first: rich.day_first, last: rich.day_last, by_date: rich.by_date };
};
const sameDay = bounds({
	'2026-12-21': { A: typed('09:10', '18:00'), B: typed('09:20', '18:30') }
});
assert.equal(sameDay.first.str, '09:10');
assert.equal(sameDay.last.str, '18:30');
assert.equal(sameDay.by_date['2026-12-21'].first_min, 550);
assert.equal(sameDay.by_date['2026-12-21'].last_min, 1110);
// Minutes are compared as a time of day, not digit by digit.
const hourRollover = bounds({
	'2026-12-21': { A: typed('09:50', '10:05'), B: typed('10:00', '09:55') }
});
assert.equal(hourRollover.first.str, '09:50');
assert.equal(hourRollover.last.str, '10:05');
const earlierMinute = bounds({
	'2026-12-21': { A: typed('09:05', '09:01'), B: typed('08:59', '09:02') }
});
assert.equal(earlierMinute.first.str, '08:59');
assert.equal(earlierMinute.last.str, '09:02');
// The newest day is walked first: an older day takes the first place only.
const twoDays = bounds({
	'2026-12-21': { A: typed('01:00', '02:00') },
	'2026-12-20': { A: typed('22:00', '23:00') }
});
assert.deepEqual(twoDays.first, { date: '2026-12-20', hh: 22, mm: 0, str: '22:00' });
assert.deepEqual(twoDays.last, { date: '2026-12-21', hh: 2, mm: 0, str: '02:00' });
for (const bad of ['9:30', '09:30x', 'x09:30', '0930', 930, '', null]) {
	const nothing = bounds({ '2026-12-21': { A: typed(bad, bad) } });
	assert.equal(nothing.first, null, `first ${bad}`);
	assert.equal(nothing.last, null, `last ${bad}`);
	assert.equal(nothing.by_date['2026-12-21'].first_min, null, `day first ${bad}`);
	assert.equal(nothing.by_date['2026-12-21'].last_min, null, `day last ${bad}`);
}
console.log('ok the first and last typed minutes are the earliest and latest valid ones');

const battery = (count, min, max) => ({
	_system: { battery_count: count, battery_sum: 100, battery_min: min, battery_max: max }
});
const power = figures({
	'2026-12-21': battery(1, 50, 60),
	'2026-12-20': battery(1, 30, 80),
	'2026-12-19': battery(1, 40, 70),
	'2026-12-18': battery(1, null, undefined),
	'2026-12-17': battery(0, 1, 99)
}).rich.system;
assert.deepEqual(
	[power.battery_min, power.battery_max, power.battery_count, power.battery_sum],
	[30, 80, 4, 400]
);
const unmeasured = figures({ '2026-12-21': battery(0, 1, 99) }).rich.system;
assert.deepEqual([unmeasured.battery_min, unmeasured.battery_max], [null, null]);
const bare = figures({ '2026-12-21': { _system: { battery_count: 2 } } }).rich.system;
assert.deepEqual([bare.battery_sum, bare.battery_count, bare.battery_min], [0, 2, null]);
const flat = figures({ '2026-12-21': { _system: { battery_count: 1, battery_min: 0 } } });
assert.equal(flat.rich.system.battery_min, 0, 'an empty battery is a reading');
console.log('ok the battery range covers the measured days only');

const split = figures(
	{ '2026-12-21': { P: app(5), N: app(7), Z: app(11), U: app(13) } },
	'userCategories = { P: { type: "a", score: 1 }, N: { type: "b", score: -1 }, Z: { type: "c", score: 0 } }'
).rich.prod_split;
assert.deepEqual(split, { positive_ms: 5, neutral_ms: 24, negative_ms: 7 });
console.log('ok screen time splits by the sign of the type score');
