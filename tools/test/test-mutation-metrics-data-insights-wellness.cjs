// tools/test/test-mutation-metrics-data-insights-wellness.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Wellness Card
 * DESCRIPTION:
 * Draws the wellness card of the real page and reads its signal, streaks, long
 * sessions, passive time and the load of each finger.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	insightsPage,
	shown,
	card,
	label,
	words
} = require('./support/metrics-data-insights-page.cjs');

const CHART = 'wellness_finger_load_container';
const FIGURES = [
	'wellness_val',
	'wellness_active_ratio',
	'wellness_finger_streak',
	'wellness_hand_streak',
	'wellness_long_sessions',
	'wellness_autorepeat',
	'wellness_focus_latency',
	'wellness_passive_ms'
];
const NINETY_MINUTES = 90 * 60 * 1000;

function drawn({ kc = {}, ...figures }) {
	const counts = Object.fromEntries(Object.entries(kc).map(([key, count]) => [key, { count }]));
	const page = insightsPage({ data: { kc: counts }, ...figures });
	page.run('render_wellness_kpi()');
	return page;
}

const apps = (...list) =>
	drawn({ days: Object.fromEntries(list.map((a, i) => [`2026-09-0${i + 1}`, { code: a }])) });

test('the figures add up the period and keep the longest streaks', () => {
	const page = apps(
		{
			chars: 600,
			time: 30000,
			app_time_ms: 100000,
			auto_repeat_count: 6,
			same_finger_streak_max: 5,
			same_hand_streak_max: 9,
			focus_to_first_key_sum_ms: 900,
			focus_to_first_key_count: 2
		},
		{
			chars: 400,
			time: 20000,
			app_time_ms: 100000,
			auto_repeat_count: 4,
			same_finger_streak_max: 3,
			same_hand_streak_max: 2,
			focus_to_first_key_sum_ms: 300,
			focus_to_first_key_count: 1
		},
		{ chars: 0 }
	);
	const keys = label(page, 'unit_keyspressed');
	assert.deepEqual(shown(page, ...FIGURES), [
		label(page, 'signal_equilibre'),
		'25,0 %',
		`5 ${keys}`,
		`9 ${keys}`,
		'0',
		'10 (1,00 %)',
		'400 ms (n=3)',
		'—'
	]);
	assert.ok(page.html('wellness_val').includes('var(--ekpi-roi-ink)'));
	assert.equal(card(page, 'wellness'), 'figures');
});

test('the signal warns from each threshold on', () => {
	const long = { chars: 1, session_longest_ms: NINETY_MINUTES };
	const short = { chars: 1, session_longest_ms: NINETY_MINUTES - 1 };
	for (const [days, signal, ink] of [
		[[short], 'signal_equilibre', 'roi'],
		[
			[{ chars: 1, same_finger_streak_max: 5, same_hand_streak_max: 11 }],
			'signal_equilibre',
			'roi'
		],
		[[long], 'signal_surveille', 'lexical'],
		[[{ chars: 1, same_finger_streak_max: 6 }], 'signal_surveille', 'lexical'],
		[[{ chars: 1, same_finger_streak_max: 7 }], 'signal_surveille', 'lexical'],
		[[{ chars: 1, same_hand_streak_max: 12 }], 'signal_surveille', 'lexical'],
		[[long, long], 'signal_vigilance', 'errors'],
		[[{ chars: 1, same_finger_streak_max: 8 }], 'signal_vigilance', 'errors']
	]) {
		const page = apps(...days);
		assert.equal(page.text('wellness_val'), label(page, signal), JSON.stringify(days));
		assert.ok(page.html('wellness_val').includes(`color:var(--ekpi-${ink}-ink);`), signal);
	}
	assert.equal(apps(long, long, long).text('wellness_long_sessions'), '3');
});

test('with nothing typed every line is a dash and no signal is given', () => {
	const page = apps({ same_finger_streak_max: 0, auto_repeat_count: 0 });
	assert.deepEqual(shown(page, ...FIGURES), ['—', '—', '—', '—', '0', '—', '—', '—']);
	assert.equal(page.html('wellness_val'), '<span style="">—</span>');
	assert.equal(card(page, 'wellness'), label(page, 'no_data'));
	assert.equal(page.html(CHART), '');
});

test('the smallest figures are shown as they are', () => {
	const page = apps({
		chars: 1,
		app_time_ms: 1,
		time: 1,
		same_finger_streak_max: 1,
		same_hand_streak_max: 1,
		auto_repeat_count: 1,
		focus_to_first_key_count: 1,
		focus_to_first_key_sum_ms: 1
	});
	const keys = label(page, 'unit_keyspressed');
	assert.deepEqual(shown(page, ...FIGURES).slice(1, 7), [
		'100,0 %',
		`1 ${keys}`,
		`1 ${keys}`,
		'0',
		'1 (100,00 %)',
		'1 ms (n=1)'
	]);
	assert.equal(card(page, 'wellness'), 'figures');
	// A held key with no character counted is not divided by zero.
	assert.equal(apps({ auto_repeat_count: 2 }).text('wellness_autorepeat'), '2 (200,00 %)');
});

test('locked and sleeping time of the period is passive, whatever the applications', () => {
	const sys = (locked_ms, sleep_ms) => ({ _system: { locked_ms, sleep_ms } });
	const days = {
		'2026-09-01': sys(1000, 0),
		'2026-09-02': sys(2000, 4000),
		'2026-09-03': sys(undefined, 8000),
		'2026-09-04': sys(16000),
		'2026-09-05': {},
		'2026-09-06': null
	};
	const passive = (start, end) => drawn({ days, apps: [], start, end }).text('wellness_passive_ms');
	assert.equal(passive('', ''), '31 s');
	assert.equal(passive('2026-09-02', '2026-09-03'), '14 s');
	assert.equal(drawn({ days: { '2026-09-01': sys(1, 0) } }).text('wellness_passive_ms'), '1 ms');
	const none = insightsPage({});
	none.context.metrics_manifest = undefined;
	none.state.manifest_dates_sorted = ['2026-09-01'];
	none.context.metrics_manifest = { '2026-09-01': {} };
	none.run('render_wellness_kpi()');
	assert.equal(none.text('wellness_passive_ms'), '—');
});

/** Each finger row as its cells, its bar width, color and ink. */
function fingers(page) {
	const bars = [...page.html(CHART).matchAll(/width:([\d.]+)%;background:([^"]*)"/g)];
	const inks = [...page.html(CHART).matchAll(/<span style="([^"]*)">/g)];
	return page.rows(CHART).map((row, i) => ({
		cells: row,
		width: Number(bars[i][1]),
		color: bars[i][2],
		ink: inks[i][1]
	}));
}

test('each finger shows its hand, share and strokes, heavy ones in red', () => {
	// Keycodes: a (0), s (1), d (2), f and g (3, 5), h (4), k (40), l (37), ; (41).
	const page = drawn({ kc: { 0: 40, 1: 18, 3: 20, 5: 10, 4: 12, 49: 0, 9999: 500 } });
	const rows = fingers(page);
	assert.deepEqual(
		rows.map((row) => [row.cells[2], row.cells[3], row.width]),
		[
			['40,0 %', '40', 100],
			['18,0 %', '18', 45],
			['0,0 %', '0', 0],
			['30,0 %', '30', 75],
			['12,0 %', '12', 30],
			['0,0 %', '0', 0],
			['0,0 %', '0', 0],
			['0,0 %', '0', 0]
		]
	);
	const red = 'color:var(--scale-red-ink);font-weight:600;';
	assert.deepEqual(
		rows.map((row) => row.ink),
		[red, '', '', red, '', '', '', '']
	);
	const mark = 'var(--subject-mark)';
	const second = 'var(--subject-second)';
	assert.deepEqual(
		rows.map((row) => row.color),
		[mark, mark, mark, mark, second, second, second, second]
	);
	const finger = (name) => [
		...page.run(`[finger_bare_name('${name}'), finger_hand_letter('${name}')]`)
	];
	const order = ['r_pinky', 'r_ring', 'r_mid', 'r_idx', 'l_idx', 'l_mid', 'l_ring', 'l_pinky'];
	assert.deepEqual(
		rows.map((row) => row.cells.slice(0, 2)),
		order.map(finger)
	);
	assert.ok(page.text(CHART).startsWith(words(label(page, 'label_finger_load_dist'))));
	assert.match(page.html(CHART), /<\/tr><tr>/);
});

test('one stroke is a load, shown even without any character', () => {
	const page = drawn({ kc: { 0: 1, 1: undefined } });
	assert.equal(card(page, 'wellness'), 'figures');
	assert.equal(fingers(page)[0].cells[2], '100,0 %');
	assert.equal(fingers(page)[0].width, 100, 'the busiest finger fills its bar');
});

test('a finger above eighteen percent of the strokes is red', () => {
	const rows = fingers(drawn({ kc: { 0: 19, 1: 81 } }));
	assert.match(rows[0].ink, /scale-red-ink/);
});

test('a day missing a counter takes nothing from the others', () => {
	const page = apps(
		{ chars: 1 },
		{
			chars: 1,
			app_time_ms: 1000,
			time: 500,
			same_finger_streak_max: 6,
			same_hand_streak_max: 12,
			focus_to_first_key_sum_ms: 1,
			focus_to_first_key_count: 1
		},
		{ chars: 1 }
	);
	const keys = label(page, 'unit_keyspressed');
	assert.deepEqual(shown(page, ...FIGURES).slice(1, 4), ['50,0 %', `6 ${keys}`, `12 ${keys}`]);
	assert.equal(page.text('wellness_focus_latency'), '1 ms (n=1)');
});

test('a lock or a sleep alone is passive time to the millisecond', () => {
	for (const sys of [{ locked_ms: 500 }, { sleep_ms: 500 }]) {
		const page = drawn({ days: { '2026-09-01': { _system: sys } } });
		assert.equal(page.text('wellness_passive_ms'), '500 ms');
	}
});

test('strokes of the thumbs alone leave every finger bar empty', () => {
	const page = drawn({ kc: { 49: 5 } });
	assert.ok(fingers(page).every((row) => row.width === 0));
});
