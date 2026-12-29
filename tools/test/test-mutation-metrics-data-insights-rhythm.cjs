// tools/test/test-mutation-metrics-data-insights-rhythm.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Rhythm and Sessions Cards
 * DESCRIPTION:
 * Draws the burst and session cards of the real page from several days and reads
 * the peaks, the regularity of the delays and the histogram of burst lengths.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { insightsPage, shown, card, label } = require('./support/metrics-data-insights-page.cjs');

const CHART = 'rhythm_distribution_container';
const RHYTHM = ['rhythm_val', 'rhythm_max_chars', 'rhythm_count', 'rhythm_mean_delay', 'rhythm_cv'];
const SESSIONS = [
	'sessions_val',
	'sessions_total_time',
	'sessions_longest_time',
	'sessions_longest_chars',
	'sessions_avg_time'
];

function drawn(render, ...apps) {
	const days = Object.fromEntries(apps.map((app, i) => [`2026-09-0${i + 1}`, { code: app }]));
	const page = insightsPage({ days });
	page.run(`${render}()`);
	return page;
}

const rhythm = (...apps) => drawn('render_rhythm_kpi', ...apps);
const sessions = (...apps) => drawn('render_sessions_kpi', ...apps);

const widths = (page) =>
	[...page.html(CHART).matchAll(/height:100%;width:([\d.]+)%/g)].map((match) => Number(match[1]));

test('bursts add up, the peaks are the best of the period', () => {
	// Delays 100 and 300 ms: mean 200 ms, deviation 100 ms.
	const page = rhythm(
		{
			burst_count_total: 2,
			burst_max_chars: 40,
			burst_max_cpm: 410.4,
			burst_inter_delay_count: 1,
			burst_inter_delay_sum: 100,
			burst_inter_delay_sumsq: 10000
		},
		{
			burst_count_total: 3,
			burst_max_chars: 90,
			burst_max_cpm: 320,
			burst_inter_delay_count: 1,
			burst_inter_delay_sum: 300,
			burst_inter_delay_sumsq: 90000
		},
		{ burst_max_chars: 5, burst_max_cpm: 5 }
	);
	assert.deepEqual(shown(page, ...RHYTHM), [
		`410 ${label(page, 'unit_cpm_burst')}`,
		`90 ${label(page, 'col_chars')}`,
		'5',
		'200 ms',
		'0,50'
	]);
	assert.equal(card(page, 'rhythm'), 'figures');
});

test('with one delay the regularity is that of a metronome', () => {
	const page = rhythm({
		burst_count_total: 1,
		burst_inter_delay_count: 1,
		burst_inter_delay_sum: 150,
		burst_inter_delay_sumsq: 22500
	});
	assert.deepEqual(shown(page, 'rhythm_mean_delay', 'rhythm_cv'), ['150 ms', '0,00']);
});

test('one delay has no spread, though the drivers round its sum and its square apart', () => {
	// One delay of 150.5 ms: Linux and macOS store a sum of 150 and a square of 22,650.
	const page = rhythm({
		burst_inter_delay_count: 1,
		burst_inter_delay_sum: 150,
		burst_inter_delay_sumsq: 22650
	});
	assert.deepEqual(shown(page, 'rhythm_mean_delay', 'rhythm_cv'), ['150 ms', '0,00']);
});

test('a rounding below zero or null delays leave the regularity at zero', () => {
	for (const [sum, sumsq] of [
		[300, 1],
		[0, 4]
	]) {
		const page = rhythm({
			burst_inter_delay_count: 1,
			burst_inter_delay_sum: sum,
			burst_inter_delay_sumsq: sumsq
		});
		assert.equal(page.text('rhythm_cv'), '0,00');
	}
});

test('without any burst the card says so', () => {
	const page = rhythm({ chars: 3 });
	assert.deepEqual(shown(page, ...RHYTHM), [
		`0 ${label(page, 'unit_cpm_burst')}`,
		'—',
		'0',
		'—',
		'—'
	]);
	assert.equal(card(page, 'rhythm'), label(page, 'no_data'));
	assert.equal(page.html(CHART), '');
});

test('one burst of one character shows the card', () => {
	const page = rhythm({ burst_count_total: 1, burst_max_chars: 1, burst_max_cpm: 1 });
	assert.equal(card(page, 'rhythm'), 'figures');
	assert.equal(page.text('rhythm_max_chars'), `1 ${label(page, 'col_chars')}`);
});

test('the histogram counts the bursts of each length class', () => {
	const page = rhythm(
		{ burst_length_buckets: { 1: 2, 5: 4, '500+': 1, 7: 99 } },
		{ burst_length_buckets: { 5: 4, 200: 2, 10: 0 } }
	);
	const chars = label(page, 'col_chars');
	assert.deepEqual(page.rows(CHART), [
		[`≤ 1 ${chars}`, '', '2'],
		[`≤ 5 ${chars}`, '', '8'],
		[`≤ 10 ${chars}`, '', '0'],
		[`≤ 20 ${chars}`, '', '0'],
		[`≤ 50 ${chars}`, '', '0'],
		[`≤ 100 ${chars}`, '', '0'],
		[`≤ 200 ${chars}`, '', '2'],
		[`≤ 500 ${chars}`, '', '0'],
		[`> 500 ${chars}`, '', '1']
	]);
	assert.deepEqual(widths(page), [25, 100, 0, 0, 0, 0, 25, 0, 12.5]);
	assert.ok(page.html(CHART).includes(label(page, 'label_burst_length_dist')));
	assert.match(page.html(CHART), /<\/tr><tr>/);
	// Each bar is drawn over its track.
	assert.equal(page.html(CHART).split('background:var(--subject-tint)').length, 10);
	const single = rhythm({ burst_length_buckets: { 20: 1 } });
	assert.deepEqual(widths(single), [0, 0, 0, 100, 0, 0, 0, 0, 0]);
});

test('a histogram with no burst left is removed', () => {
	const page = rhythm({ burst_length_buckets: { 5: 1 } });
	page.context.metrics_manifest = {};
	page.run('render_rhythm_kpi()');
	assert.equal(page.html(CHART), '');
});

test('sessions add up and keep the longest one', () => {
	const page = sessions(
		{
			session_count_total: 2,
			session_total_active_ms: 600000,
			session_longest_ms: 400000,
			session_longest_chars: 900
		},
		{
			session_count_total: 1,
			session_total_active_ms: 300000,
			session_longest_ms: 200000,
			session_longest_chars: 100
		},
		{ chars: 1 }
	);
	assert.deepEqual(shown(page, ...SESSIONS), [
		`3 ${label(page, 'unit_sessions')}`,
		'15 min',
		'6 min 40 s',
		`900 ${label(page, 'col_chars')}`,
		'5 min'
	]);
	assert.equal(card(page, 'sessions'), 'figures');
});

test('a single one-millisecond session is shown as it is', () => {
	const page = sessions({
		session_count_total: 1,
		session_total_active_ms: 1,
		session_longest_ms: 1,
		session_longest_chars: 1
	});
	assert.deepEqual(shown(page, ...SESSIONS).slice(1), [
		'1 ms',
		'1 ms',
		`1 ${label(page, 'col_chars')}`,
		'1 ms'
	]);
	assert.equal(card(page, 'sessions'), 'figures');
});

test('without any session every figure is a dash', () => {
	const page = sessions({ chars: 4 });
	assert.deepEqual(shown(page, ...SESSIONS), [
		`0 ${label(page, 'unit_sessions')}`,
		'—',
		'—',
		'—',
		'—'
	]);
	assert.equal(card(page, 'sessions'), label(page, 'no_data'));
});

test('active time counted without a session has no average length', () => {
	const page = sessions({ session_total_active_ms: 5000 });
	assert.equal(page.text('sessions_avg_time'), '—');
});

test('a day without session lengths loses none of the other days', () => {
	const page = sessions(
		{ session_count_total: 1 },
		{ session_longest_ms: 2000, session_longest_chars: 7 }
	);
	assert.deepEqual(shown(page, ...SESSIONS).slice(1, 4), [
		'0 ms',
		'2 s',
		`7 ${label(page, 'col_chars')}`
	]);
});

test('a day without a burst length keeps the longest burst of the others', () => {
	const page = rhythm({}, { burst_max_chars: 12 });
	assert.equal(page.text('rhythm_max_chars'), `12 ${label(page, 'col_chars')}`);
});

/** The sessions counted over the period, each application day carrying its weight. */
function counted({ start = '', end = '', apps, listed } = {}) {
	const day = (n) => ({ session_count_total: n });
	const page = insightsPage({
		days: {
			'2026-09-01': { a: day(1), _sys: day(500), _system: day(500) },
			'2026-09-02': { '~b': day(2) },
			'2026-09-03': { a: day(4) },
			'2026-09-04': null
		},
		live: { a: day(8), b: day(16) },
		apps: apps || ['a', 'b', '_sys', '_system'],
		start,
		end
	});
	if (listed) page.state.manifest_dates_sorted = listed;
	page.run('render_sessions_kpi()');
	return Number(page.text('sessions_val').split(' ')[0]);
}

test('the period and the selected applications bound what each card adds up', () => {
	assert.equal(counted(), 31);
	assert.equal(counted({ start: '2026-09-02', end: '2026-09-02' }), 2);
	assert.equal(counted({ end: '2026-09-02' }), 3);
	assert.equal(counted({ start: '2026-09-03' }), 28);
	assert.equal(counted({ start: '2026-09-07', end: '2026-09-07' }), 24);
	assert.equal(counted({ start: '2026-09-08' }), 0);
	assert.equal(counted({ apps: ['b'] }), 18);
	assert.equal(counted({ listed: ['2026-09-03'] }), 28);
});

test('a day without delays adds no square to the regularity', () => {
	// Two delays of 100 ms beside a day that typed no burst: no spread at all.
	const timed = {
		burst_inter_delay_count: 2,
		burst_inter_delay_sum: 200,
		burst_inter_delay_sumsq: 20000
	};
	assert.equal(rhythm(timed, {}).text('rhythm_cv'), '0,00');
});

test('delays under a millisecond on average still have a regularity', () => {
	// Delays of 0 and 1 ms: mean and deviation are both half a millisecond.
	const page = rhythm({
		burst_inter_delay_count: 2,
		burst_inter_delay_sum: 1,
		burst_inter_delay_sumsq: 1
	});
	assert.equal(page.text('rhythm_cv'), '1,00');
});
