// tools/test/ui-pages/pages/metrics_charts_drawn.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Charts Drawn Test
 * DESCRIPTION:
 * What a reader sees of each chart: its series, their hues and names, its axes,
 * and the values at the edges, the first and the last minute of a day included.
 *
 * ROOT CAUSE ENCODED:
 * The accuracy of an hour was drawn on an axis that began at 50 %: an hour below
 * was left out of the drawing without a word. An hour that is none turned the
 * total of the week into « NaN ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createSuite } = require('../support/mutation-suite.cjs');
const { CHARTS, loadCharts, plain } = require('../support/metrics_charts_page.cjs');

const { test, run } = createSuite('metrics-charts-drawn');

const TODAY = '2026-03-04';
const DAYS = {
	'2026-03-03': {
		chars: 1,
		hs_chars: 1,
		llm_chars: 0,
		daily_chars: 9,
		wpm_chars: 500,
		time_ms: 120000
	},
	'2026-03-01': { chars: 9, hs_chars: 0, llm_chars: 0, daily_chars: 9, wpm_chars: 10, time_ms: 1 }
};
const ONE_DAY = { [TODAY]: DAYS['2026-03-03'] };
const WINDOW = { start_date: '2026-03-03', start_hour: 23, end_date: TODAY, end_hour: 0 };

/** The charts of a state, drawn. */
function draw(options) {
	const page = loadCharts(options);
	page.context.render_charts();
	return page;
}

// ==================================
// ======= 1/ What is drawn =========
// ==================================

const GRID = { color: 'rgba(128,128,128,0.2)' };
const FAINT = { color: 'rgba(128, 128, 128, 0.1)' };
const ZOOM = {
	pan: { enabled: false },
	zoom: { wheel: { enabled: true, modifierKey: 'ctrl' }, pinch: { enabled: true }, mode: 'x' }
};
const DATES = { maxRotation: 0, color: 'transparent' };
const DAY_MS = 86400000;
/** One line filled down to its axis. */
const area = (label, hue, tension, pointRadius) => ({
	label,
	borderColor: `rgb(${hue})`,
	backgroundColor: `rgba(${hue}, 0.2)`,
	fill: true,
	tension,
	pointRadius
});

/** A chart without its points and its bounds, which have their own tests. */
function lookOf({ type, data, options }) {
	const { scales, plugins, ...frame } = plain(options);
	delete scales.x.min;
	delete scales.x.max;
	return {
		type,
		series: plain(data.datasets).map(({ data: _points, ...series }) => series),
		x: scales.x,
		y: scales.y,
		legend: plugins.legend.display,
		zoom: plugins.zoom,
		frame
	};
}
const FRAME = { responsive: true, maintainAspectRatio: false };
const FLUSH = { ...FRAME, layout: { padding: { bottom: 0 } } };

test('the days are drawn as three sources stacked, a speed and an accuracy', () => {
	const { drawn } = draw({ state: { time_series: DAYS } });
	const x = { type: 'linear', grid: GRID, ticks: { ...DATES, stepSize: DAY_MS } };
	const source = (label, hue, alpha) => ({
		label: `ui_typing.dataset_${label}`,
		backgroundColor: `rgba(${hue}, ${alpha})`,
		fill: true,
		tension: 0.2,
		pointRadius: 0,
		pointHitRadius: 10
	});
	assert.deepEqual(lookOf(drawn.delegation_chart), {
		type: 'line',
		series: [
			source('ai', '1, 1, 1', 0.6),
			source('hs', '2, 2, 2', 0.6),
			source('manual', '3, 3, 3', 0.3)
		],
		x: { ...x, stacked: true },
		y: { stacked: true, grid: GRID },
		legend: true,
		zoom: ZOOM,
		frame: { ...FRAME, interaction: { mode: 'index', intersect: false } }
	});
	assert.deepEqual(lookOf(drawn.wpm_chart), {
		type: 'line',
		series: [area('ui_typing.dataset_speed', '4, 4, 4', 0.3, 3)],
		x,
		y: { beginAtZero: true, grid: GRID },
		legend: false,
		zoom: ZOOM,
		frame: FLUSH
	});
	assert.deepEqual(lookOf(drawn.precision_chart), {
		type: 'line',
		series: [area('ui_typing.dataset_precision', '5, 5, 5', 0.3, 3)],
		x,
		y: { beginAtZero: true, min: 0, max: 100, ticks: {}, grid: FAINT },
		legend: false,
		zoom: ZOOM,
		frame: FLUSH
	});
});

test('the share of each source is a small line without a frame', () => {
	const { drawn } = draw({ state: { time_series: DAYS } });
	for (const [id, hue] of [
		['hs_sparkline', '2, 2, 2'],
		['llm_sparkline', '1, 1, 1']
	]) {
		assert.deepEqual(lookOf(drawn[id]), {
			type: 'line',
			series: [{ borderColor: `rgb(${hue})`, borderWidth: 2, tension: 0.3, pointRadius: 0 }],
			x: {
				type: 'linear',
				display: true,
				ticks: { ...DATES, stepSize: DAY_MS, font: { size: 10 } },
				grid: { display: false }
			},
			y: {
				display: true,
				beginAtZero: true,
				ticks: { font: { size: 10 }, maxTicksLimit: 3 },
				grid: FAINT
			},
			legend: false,
			zoom: undefined,
			frame: { ...FRAME, layout: { padding: 0 } }
		});
		assert.equal(plain(drawn[id].options.plugins.tooltip).enabled, true);
	}
	const month = { '2026-03-01': DAYS['2026-03-01'], '2026-03-29': DAYS['2026-03-03'] };
	const { drawn: long } = draw({ state: { time_series: month } });
	const steps = ['wpm_chart', 'hs_sparkline'].map(
		(id) => long[id].options.scales.x.ticks.stepSize / DAY_MS
	);
	assert.deepEqual(steps, [5, 7], 'six dates on a chart, four on a small one');
});

test('one day, by the hour or by five minutes, shows its activity and its accuracy', () => {
	const cases = [
		[{ time_series: ONE_DAY }, 'touches_h', { unit: 'hour' }, 0.3],
		[
			{ time_series: ONE_DAY, hour_window: WINDOW },
			'touches_5min',
			{ unit: 'minute', stepSize: 5 },
			0.2
		]
	];
	for (const [state, activity, time, tension] of cases) {
		const { drawn } = draw({ state, now: `${TODAY}T09:00:00` });
		const x = { type: 'time', time, grid: GRID };
		const same = { type: 'line', x, legend: false, zoom: ZOOM, frame: FRAME };
		assert.deepEqual(lookOf(drawn.wpm_chart), {
			...same,
			series: [area(`ui_typing.dataset_${activity}`, '4, 4, 4', tension, 4)],
			y: { beginAtZero: true, grid: GRID }
		});
		assert.deepEqual(lookOf(drawn.precision_chart), {
			...same,
			series: [area('ui_typing.dataset_precision', '5, 5, 5', tension, 4)],
			y: { beginAtZero: false, suggestedMin: 50, max: 100, ticks: {}, grid: FAINT }
		});
	}
});

test('each drawing waits for the view that shows it', () => {
	const days = [
		'gains/origin',
		'hotstrings/hotstrings',
		'ai/ai',
		'overview/calendar',
		'rhythm/hours'
	];
	const last = ['speed/speed', 'errors/precision'];
	assert.deepEqual(draw({ state: { time_series: DAYS } }).views, [...days, ...last]);
	assert.deepEqual(draw({ state: { time_series: ONE_DAY } }).views, [...days, ...last]);
});

// ==================================
// ======= 2/ The edges =============
// ==================================

const points = (config) => plain(config.data.datasets[0].data).map(({ y }) => y);

test('a day of one character has its share, a day alone its bounds', () => {
	assert.deepEqual(points(draw({ state: { time_series: DAYS } }).drawn.hs_sparkline), [0, 100]);
	const { x } = draw({ state: { time_series: ONE_DAY } }).drawn.delegation_chart.options.scales;
	assert.deepEqual([x.min, x.max], [Date.parse(TODAY), Date.parse(TODAY)]);
});

test('an hour of mostly wrong keys stays in the drawing', () => {
	const slot = { c: 10, e_buckets: { b5000: 7 } };
	for (const state of [
		{ time_series: ONE_DAY, hourly_series: { '00': slot } },
		{ hour_window: WINDOW, minute5_series: { [`${TODAY}T00:05`]: slot } }
	]) {
		const { data, options } = draw({ state, now: `${TODAY}T09:00:00` }).drawn.precision_chart;
		assert.deepEqual(points({ data }), [30]);
		assert.equal(options.scales.y.min, undefined, 'a fixed start would leave it out');
	}
});

test('a day has twenty-four hours, midnight first', () => {
	const hourly_series = Object.fromEntries(
		['00', '23', '24', '25'].map((hour, count) => [hour, { c: count + 1 }])
	);
	const { drawn } = draw({ state: { time_series: ONE_DAY, hourly_series } });
	assert.deepEqual(points(drawn.wpm_chart), [1, 2]);
});

test('today ends an hour after now, never after midnight', () => {
	const ends = (time) => {
		const { drawn } = draw({ state: { time_series: ONE_DAY }, now: `${TODAY}T${time}` });
		return ['wpm_chart', 'precision_chart'].map((id) => plain(drawn[id].options.scales.x.max));
	};
	const at = (time) => Array(2).fill(new Date(`${TODAY}T${time}`).toJSON());
	assert.deepEqual(ends('07:20:00'), at('08:59:59'));
	assert.deepEqual(ends('23:20:00'), at('23:59:59'));
});

test('a day is told from ten characters and twenty right keys in a hundred', () => {
	const { context } = loadCharts();
	const speed = (wpm_chars, time_ms) => context.day_speed({ wpm_chars, time_ms });
	assert.equal(speed(500, 120000), 50);
	assert.equal(speed(10, 60000), 2);
	assert.equal(speed(9, 60000), null);
	assert.equal(speed(10, 1), 120000);
	assert.equal(speed(10, 0), null);
	const right = (daily_chars, b5000, more) =>
		loadCharts(more).context.day_precision({ daily_chars, daily_e_buckets: { b5000 } });
	assert.equal(right(10, 8), 20);
	assert.equal(right(100, 81), null);
	assert.equal(right(1, 0), 100);
	const sources = { hs: true, llm: true };
	assert.equal(right(10, 5, sources), 50, 'no shortcut used adds nothing');
	const written = { daily_chars: 0, hs_chars: 50, llm_chars: 50 };
	assert.equal(loadCharts(sources).context.day_precision(written), null, 'no key was typed');
});

test('a pause of a minute is said in minutes, and kept for the last hour too', () => {
	const slot = { c: 10, e_buckets: { b5000: 5, b200: 1 } };
	const state = { hour_window: WINDOW, minute5_series: { [`${TODAY}T00:05`]: slot } };
	const { drawn } = draw({ state, fields: { pause_threshold: '200' } });
	assert.deepEqual(points(drawn.precision_chart), [90]);
	const { context } = loadCharts({ fields: { pause_threshold: '60000' } });
	context._t = (key) => (key === 'ui_typing.tooltip_precision_formula' ? '{thresh}' : key);
	const info = context.document.getElementById('precision_info');
	context._fill_precision_info();
	assert.equal(info.innerHTML, '1\u00a0min');
});

test('each day of the week has its own name in the tooltips', () => {
	for (const state of [{ time_series: ONE_DAY }, { hour_window: WINDOW }]) {
		const { context, drawn } = draw({ state });
		context._t = (key) => (key === 'ui_typing.chart_slot_title' ? '{day}' : key);
		const names = [1, 2, 3, 4, 5, 6, 7].map((day) => {
			const x = new Date(2026, 2, day, 12).getTime();
			return drawn.wpm_chart.options.plugins.tooltip.callbacks.title([{ parsed: { x } }]);
		});
		assert.deepEqual(
			names,
			[0, 1, 2, 3, 4, 5, 6].map((day) => `ui_typing.day_${day}`),
			'the first of March 2026 is a Sunday'
		);
	}
});

// ==================================
// ======= 3/ The two maps ==========
// ==================================

test('the year begins 364 days ago, and a day of one character is an active one', () => {
	const mail = (chars) => ({ 'enc:Mail': { chars } });
	const manifest = { '2025-03-04': mail(5), '2025-03-05': mail(1), [TODAY]: mail(2) };
	const { maps } = draw({ manifest, now: `${TODAY}T12:00:00` });
	const { days, words } = maps.activity_calendar;
	assert.deepEqual(plain(days), { '2025-03-05': 1, [TODAY]: 2 });
	assert.deepEqual(
		[words.title, words.subtitle, words.note],
		[
			'ui_typing.calendar_title',
			'ui_typing.calendar_subtitle',
			'2 ui_typing.calendar_active_days · 3 ui_typing.calendar_chars'
		]
	);
});

test('the week is seven days of twenty-four hours, and leaves out what is no hour', () => {
	const hourly = { '09': { c: 3 }, 24: { c: 5 }, 99: { c: 5 }, '-1': { c: 5 }, x: { c: 5 } };
	const { maps } = draw({
		manifest: { [TODAY]: { 'enc:Mail': { hourly } } },
		now: `${TODAY}T12:00:00`
	});
	const { matrix, words } = maps.hour_weekday;
	assert.deepEqual(
		plain(matrix).map((hours) => hours.length),
		Array(7).fill(24)
	);
	assert.equal(matrix[2][9], 3);
	assert.deepEqual(
		[words.title, words.subtitle, words.note, words.from],
		[
			'ui_typing.heatmap_hour_title',
			'ui_typing.heatmap_hour_subtitle',
			'3 ui_typing.heatmap_hour_total',
			' data-figure-of="data: sum of the cells"'
		]
	);
});

test('today is in a period that ends today, its applications under their own names', () => {
	const today_live_data = {
		'enc:Hidden': { hourly: { 10: { c: 4 } } },
		Hidden: { hourly: { 10: { c: 9 } } }
	};
	const { maps } = draw({
		state: { today_live_data },
		fields: { date_start: TODAY, date_end: TODAY },
		now: `${TODAY}T12:00:00`
	});
	assert.equal(maps.hour_weekday.matrix[2][10], 4);
});

assert.equal(CHARTS.length, 5);
run();
