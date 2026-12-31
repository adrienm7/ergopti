// tools/test/test-mutation-screen-time-state-rollup.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Figures of a Selection
 * DESCRIPTION:
 * Publishes a small manifest in the real apps page and states every figure the
 * cards, charts and tables then read from it.
 *
 * FEATURES & RATIONALE:
 * 1. Each counter has its own value, so a swapped or dropped sum shows.
 * 2. Empty entries sit beside the full ones: a missing counter counts for zero.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** Loads the page and returns its figures for a manifest and user types. */
function aggregate(manifest, categories = {}, filters = '') {
	const { context } = loadMetricsAppsPage();
	context.fixture = JSON.stringify([manifest, categories]);
	vm.runInContext(`[manifestData, userCategories] = JSON.parse(fixture); ${filters}`, context);
	return structuredClone(vm.runInContext('getAggregatedData()', context));
}

const COUNTERS = {
	time: 7,
	think_time: 11,
	chars: 13,
	hs_chars: 17,
	llm_chars: 19,
	hs_triggers: 23,
	llm_triggers: 29,
	bs_total: 31,
	cascade_count_total: 37,
	recovery_time_sum_ms: 41,
	recovery_time_count: 43,
	auto_repeat_count: 47,
	char_letter: 53,
	char_digit: 59,
	char_punct: 61,
	char_space: 67,
	char_other: 71,
	session_count_total: 73,
	session_total_active_ms: 79,
	burst_count_total: 83,
	focus_to_first_key_sum_ms: 89,
	focus_to_first_key_count: 97
};
const counters = (factor) =>
	Object.fromEntries(Object.entries(COUNTERS).map(([name, value]) => [name, value * factor]));
const maxima = (ms, chars, cpm, burst, cascade, finger, hand) => ({
	session_longest_ms: ms,
	session_longest_chars: chars,
	burst_max_cpm: cpm,
	burst_max_chars: burst,
	cascade_max_len: cascade,
	same_finger_streak_max: finger,
	same_hand_streak_max: hand
});
const system = (factor) => ({
	locked_ms: factor,
	sleep_ms: 2 * factor,
	passive_count: 3 * factor,
	awake_ms: 4 * factor,
	wifi_changes: 5 * factor,
	space_switches: 6 * factor,
	audio_muted_ms: 7 * factor,
	night_wake_count: 8 * factor
});

// 2026-12-19 is a Saturday, 20 a Sunday, 21 a Monday.
const MANIFEST = {
	'2026-12-21': {
		_system: {
			...system(10),
			battery_count: 2,
			battery_sum: 150,
			battery_min: 40,
			battery_max: 90
		},
		_sys: { sleep: 1, unlock: 2, spaces: 3, wifi: { home: 4 } },
		Code: {
			...counters(10),
			...maxima(5400000, 500, 300, 50, 5, 3, 4),
			category: 'Developer tools',
			app_time_ms: 600000,
			awake_ms: 120000,
			hourly: { '09': { time_ms: 300000, c: 30 }, 10: { time_ms: 150000, c: 10 } },
			switches_to: { Mail: 3, Slack: 1 },
			first_typed_min: '09:30',
			last_typed_min: '17:00',
			kc_hold: { 56: { s: 100, n: 2, m: 60, tap: 1, hold: 1 } },
			layouts_seen: { fr: 2 },
			session_durations: [1, 2],
			win_titles: { Doc: { c: 1, ms: 10 } },
			burst_length_buckets: { '1-5': 2 }
		},
		Mail: {
			...counters(100),
			...maxima(6000000, 900, 400, 60, 9, 6, 8),
			app_time_ms: 6000000,
			hourly: { '09': { time_ms: 1000, c: 5 } },
			switches_to: { Code: 5 },
			first_typed_min: '08:15',
			last_typed_min: '16:00',
			kc_hold: { 56: { s: 300, n: 3, m: 200, tap: 2, hold: 1 } },
			layouts_seen: { fr: 3, us: 1 },
			burst_length_buckets: { '1-5': 3, '6+': 0 }
		}
	},
	'2026-12-20': {
		_system: {
			...system(100),
			battery_count: 1,
			battery_sum: 70,
			battery_min: 70,
			battery_max: 70
		},
		_sys: { sleep: 10, unlock: 20, spaces: 30, wifi: { home: 40, cafe: 2 } },
		Code: {
			...counters(1),
			...maxima(5399999, 100, 100, 10, 1, 1, 2),
			category: 'Games',
			app_time_ms: 60000,
			hourly: { 11: {}, 23: { time_ms: 60000, c: 4 } },
			switches_to: { Mail: 4 },
			first_typed_min: '23:05',
			last_typed_min: '23:50',
			kc_hold: { 56: { s: 5, n: 1, m: 5, tap: 1 }, 59: {} },
			layouts_seen: { fr: 4, de: 0 },
			session_durations: [3],
			win_titles: { Doc: { c: 2, ms: 20 }, Vide: {} }
		},
		Vide: {}
	},
	'2026-12-19': { _system: {}, _sys: {} },
	'2026-12-18': null,
	'not a day': { Code: counters(1000) }
};
const TYPES = { Code: { type: 'Atelier', score: 2 }, Mail: { type: 'Courrier', score: -1 } };

const data = aggregate(MANIFEST, TYPES);
const rich = data.rich;
const sum = (name) => COUNTERS[name] * 111;

assert.deepEqual(rich.date_range, { start: '2026-12-18', end: '2026-12-21', days: 4 });
assert.deepEqual(rich.time, {
	focus_ms: 480000 + 6000000 + 60000,
	active_ms: sum('time'),
	think_ms: sum('think_time'),
	passive_locked_ms: 110,
	passive_sleep_ms: 220,
	passive_count: 330,
	awake_ms: 440
});
assert.deepEqual(rich.system, {
	wifi_changes: 550,
	space_switches: 660,
	battery_sum: 220,
	battery_count: 3,
	battery_min: 40,
	battery_max: 90,
	audio_muted_ms: 770,
	night_wake_count: 880
});
assert.deepEqual(data._sys, {
	wifi: { home: 44, cafe: 2 },
	power: {},
	sleep: 11,
	unlock: 22,
	spaces: 33
});
assert.deepEqual(rich.typing, {
	chars: sum('chars'),
	hs_chars: sum('hs_chars'),
	llm_chars: sum('llm_chars'),
	hs_triggers: sum('hs_triggers'),
	llm_triggers: sum('llm_triggers'),
	bs_total: sum('bs_total'),
	cascade_count_total: sum('cascade_count_total'),
	cascade_max_len: 9,
	recovery_time_sum_ms: sum('recovery_time_sum_ms'),
	recovery_time_count: sum('recovery_time_count'),
	auto_repeat_count: sum('auto_repeat_count'),
	char_letter: sum('char_letter'),
	char_digit: sum('char_digit'),
	char_punct: sum('char_punct'),
	char_space: sum('char_space'),
	char_other: sum('char_other')
});
assert.deepEqual(rich.sessions, {
	count: sum('session_count_total'),
	total_active_ms: sum('session_total_active_ms'),
	longest_ms: 6000000,
	longest_chars: 900,
	longest_app: 'Mail',
	rows: [
		{ date: '2026-12-21', app: 'Code', ms: 5400000, chars: 500 },
		{ date: '2026-12-21', app: 'Mail', ms: 6000000, chars: 900 },
		{ date: '2026-12-20', app: 'Code', ms: 5399999, chars: 100 }
	]
});
assert.equal(rich.long_sessions, 2, 'a session of exactly ninety minutes is a long one');
assert.deepEqual(rich.bursts, {
	count: sum('burst_count_total'),
	max_cpm: 400,
	max_chars: 60,
	length_buckets: { '1-5': 5, '6+': 0 }
});
assert.deepEqual(rich.ergonomics, { same_finger_streak_max: 6, same_hand_streak_max: 8 });
assert.deepEqual(rich.focus_latency, {
	sum_ms: sum('focus_to_first_key_sum_ms'),
	count: sum('focus_to_first_key_count')
});
assert.deepEqual(rich.day_first, { date: '2026-12-20', hh: 23, mm: 5, str: '23:05' });
assert.deepEqual(rich.day_last, { date: '2026-12-21', hh: 17, mm: 0, str: '17:00' });
assert.deepEqual(rich.kc_hold, {
	56: { s: 405, n: 6, m: 200, tap: 4, hold: 2 },
	59: { s: 0, n: 0, m: 0, tap: 0, hold: 0 }
});
assert.deepEqual(rich.layouts, { fr: 9, us: 1, de: 0 });
assert.deepEqual(rich.by_hour, {
	'09': { time_ms: 241000, chars: 35, score_x_ms: 479000 },
	10: { time_ms: 120000, chars: 10, score_x_ms: 240000 },
	11: { time_ms: 0, chars: 0, score_x_ms: 0 },
	23: { time_ms: 60000, chars: 4, score_x_ms: 120000 }
});
assert.deepEqual(rich.ribbon, {
	'2026-12-21': { '09': { Atelier: 240000, Courrier: 1000 }, 10: { Atelier: 120000 } },
	'2026-12-20': { 11: { Atelier: 0 }, 23: { Atelier: 60000 } }
});
assert.deepEqual(rich.hour_weekday, {
	'09|0': { time_ms: 241000, chars: 35 },
	'10|0': { time_ms: 120000, chars: 10 },
	'11|6': { time_ms: 0, chars: 0 },
	'23|6': { time_ms: 60000, chars: 4 }
});
const emptyDay = {
	time_ms: 0,
	active_ms: 0,
	chars: 0,
	switches: 0,
	sessions: 0,
	by_category: {},
	first_min: null,
	last_min: null
};
assert.deepEqual(rich.by_date, {
	'2026-12-21': {
		time_ms: 6480000,
		active_ms: 770,
		chars: 1430,
		switches: 9,
		sessions: 8030,
		by_category: { Atelier: 480000, Courrier: 6000000 },
		first_min: 8 * 60 + 15,
		last_min: 17 * 60
	},
	'2026-12-20': {
		time_ms: 60000,
		active_ms: 7,
		chars: 13,
		switches: 4,
		sessions: 73,
		by_category: { Atelier: 60000, Général: 0 },
		first_min: 23 * 60 + 5,
		last_min: 23 * 60 + 50
	},
	'2026-12-19': emptyDay
});
assert.deepEqual(rich.by_weekday, {
	0: { time_ms: 6480000, chars: 1430 },
	5: { time_ms: 0, chars: 0 },
	6: { time_ms: 60000, chars: 13 }
});
assert.deepEqual(rich.by_category, {
	Atelier: { time_ms: 540000, chars: 143, active_ms: 77 },
	Courrier: { time_ms: 6000000, chars: 1300, active_ms: 700 },
	Général: { time_ms: 0, chars: 0, active_ms: 0 }
});
assert.deepEqual(rich.weekday_category, {
	0: { Atelier: 480000, Courrier: 6000000 },
	6: { Atelier: 60000, Général: 0 }
});
assert.deepEqual(rich.prod_split, { positive_ms: 540000, neutral_ms: 0, negative_ms: 6000000 });
assert.deepEqual(rich.timeline_day, {
	date: '2026-12-21',
	rows: [
		// « 10 » is an integer key, so it is walked before « 09 ».
		{ app: 'Code', hour: '10', ms: 120000 },
		{ app: 'Code', hour: '09', ms: 240000 },
		{ app: 'Mail', hour: '09', ms: 1000 }
	]
});
assert.deepEqual(data.timeline, {
	'2026-12-21': { Atelier: 480000, Courrier: 6000000 },
	'2026-12-20': { Atelier: 60000, Général: 0 }
});
console.log('ok the rollup of a week adds up every counter, hour and type');

const code = data.apps.Code;
const own = (name) => COUNTERS[name] * 11;
assert.deepEqual(code, {
	time_ms: 540000,
	typing_time: own('time') + own('think_time'),
	switches: { Mail: 7, Slack: 1 },
	category: 'Games',
	awake_ms: 120000,
	modal_hourly: {
		'09': { time_ms: 240000, chars: 30 },
		10: { time_ms: 120000, chars: 10 },
		11: { time_ms: 0, chars: 0 },
		23: { time_ms: 60000, chars: 4 }
	},
	chars: own('chars'),
	hs_chars: own('hs_chars'),
	llm_chars: own('llm_chars'),
	bs_total: own('bs_total'),
	session_count: own('session_count_total'),
	session_total_active_ms: own('session_total_active_ms'),
	session_longest_ms: 5400000,
	session_longest_chars: 500,
	burst_max_cpm: 300,
	focus_latency_sum_ms: own('focus_to_first_key_sum_ms'),
	focus_latency_count: own('focus_to_first_key_count'),
	recovery_sum_ms: own('recovery_time_sum_ms'),
	recovery_count: own('recovery_time_count'),
	cascade_count: own('cascade_count_total'),
	auto_repeat_count: own('auto_repeat_count'),
	same_finger_streak_max: 3,
	kc_hold_sum_ms: 105,
	kc_hold_count: 3,
	session_durations: [1, 2, 3],
	win_titles: { Doc: { c: 3, ms: 30 }, Vide: { c: 0, ms: 0 } },
	modal_layouts: { fr: 6, de: 0 }
});
assert.deepEqual(data.apps.Mail.switches, { Code: 5 });
assert.deepEqual(data.apps.Vide, {
	time_ms: 0,
	typing_time: 0,
	switches: {},
	category: undefined,
	awake_ms: 0,
	chars: 0,
	hs_chars: 0,
	llm_chars: 0,
	bs_total: 0,
	session_count: 0,
	session_total_active_ms: 0,
	session_longest_chars: 0,
	focus_latency_sum_ms: 0,
	focus_latency_count: 0,
	recovery_sum_ms: 0,
	recovery_count: 0,
	cascade_count: 0,
	auto_repeat_count: 0
});
assert.deepEqual(Object.keys(data.apps), ['Code', 'Mail', 'Vide']);
console.log('ok each application keeps its own figures for the table and its drill-down');
