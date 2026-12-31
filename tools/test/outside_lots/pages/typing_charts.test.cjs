// tools/test/outside_lots/pages/typing_charts.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Charts Test
 * DESCRIPTION:
 * What the typing window asks its drawing library for: each curve in its own
 * color, on an axis that starts and ends where it should, with the zoom, the
 * legend and the marks that make it readable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { test } = require('node:test');
const { typingPage } = require('../support/statistics_page.cjs');
const { plain } = require('../support/page_scripts.cjs');

const MINUTE = 60000;
const GRID = { color: 'rgba(128,128,128,0.2)' };
const PALE_GRID = { color: 'rgba(128, 128, 128, 0.1)' };
const ZOOM = {
	pan: { enabled: false },
	zoom: { wheel: { enabled: true, modifierKey: 'ctrl' }, pinch: { enabled: true }, mode: 'x' }
};
const CANVASES = [
	'delegation_chart',
	'wpm_chart',
	'precision_chart',
	'hs_sparkline',
	'llm_sparkline'
];

/** The typing window over a library that keeps what each canvas was asked to show. */
function open(state = {}) {
	const page = typingPage();
	const { context, elements, read, set } = page;
	const drawn = {};
	context.Chart = class {
		constructor(canvas, config) {
			drawn[canvas] = config;
		}
		destroy() {}
	};
	for (const id of CANVASES)
		elements.set(id, { getContext: (kind) => (assert.equal(kind, '2d'), id) });
	const views = [];
	context.draw_in_view = (view, id, draw) => (views.push(`${view}/${id}`), draw());
	context.__state = {
		time_series: {},
		hourly_series: {},
		minute5_series: {},
		hour_window: null,
		...state
	};
	vm.runInContext('Object.assign(app_state, __state)', context);
	/** What a canvas was asked, without its functions, its data and its words apart. */
	const asked = (id) => {
		const { type, data, options } = plain(drawn[id]);
		const datasets = data.datasets.map(({ label, data: _data, ...look }) => look);
		return { type, datasets, options };
	};
	const labels = (id) => plain(drawn[id].data.datasets.map(({ label }) => read(label)));
	const rgb = (token) =>
		context.getComputedStyle(context.document.documentElement).getPropertyValue(token).trim();
	return { ...page, asked, drawn, labels, read, rgb, set, views };
}

const day = (more) => ({
	chars: 100,
	hs_chars: 20,
	llm_chars: 10,
	daily_chars: 70,
	wpm_chars: 500,
	time_ms: MINUTE,
	daily_e_buckets: {},
	...more
});
const DAYS = { '2026-03-01': day(), '2026-03-03': day() };
const [FIRST, LAST] = Object.keys(DAYS).map((key) => Date.parse(`${key}T00:00:00Z`));

/** The look of a filled curve. */
const curve = (rgb, tension, pointRadius) => ({
	borderColor: `rgb(${rgb})`,
	backgroundColor: `rgba(${rgb}, 0.2)`,
	fill: true,
	tension,
	pointRadius
});
/** The options every chart of the window shares. */
const options = (x, y, more) => ({
	responsive: true,
	maintainAspectRatio: false,
	plugins: { legend: { display: false }, zoom: ZOOM, tooltip: { callbacks: {} } },
	scales: { x, y },
	...more
});

test('each drawing belongs to the view that shows it', () => {
	const page = open({ time_series: DAYS });
	page.context.render_charts();
	assert.deepEqual(page.views, [
		'gains/origin',
		'hotstrings/hotstrings',
		'ai/ai',
		'overview/calendar',
		'rhythm/hours',
		'speed/speed',
		'errors/precision'
	]);
	const one = open({ time_series: { '2026-03-01': day() }, hourly_series: { '09': { c: 1 } } });
	one.context.render_charts();
	assert.deepEqual(one.views.slice(-2), ['speed/speed', 'errors/precision']);
	assert.deepEqual(
		['min', 'max'].map((end) => one.drawn.delegation_chart.options.scales.x[end]),
		[FIRST, FIRST],
		'a single day is its own first and last'
	);
});

test('who wrote the text is three areas, one on the other', () => {
	const { context, asked, labels, rgb } = open({ time_series: DAYS });
	context.render_charts();
	const area = (token, strength) => ({
		backgroundColor: `rgba(${rgb(token)}, ${strength})`,
		fill: true,
		tension: 0.2,
		pointRadius: 0,
		pointHitRadius: 10
	});
	const ticks = plain(context.day_ticks());
	assert.deepEqual(asked('delegation_chart'), {
		type: 'line',
		datasets: [
			area('--kpi-llm-rgb', 0.6),
			area('--kpi-hs-rgb', 0.6),
			area('--kpi-delegation-rgb', 0.3)
		],
		options: {
			...options(
				{ type: 'linear', min: FIRST, max: LAST, stacked: true, grid: GRID, ticks },
				{ stacked: true, grid: GRID }
			),
			interaction: { mode: 'index', intersect: false },
			plugins: { legend: { display: true }, zoom: ZOOM, tooltip: { callbacks: {} } }
		}
	});
	assert.deepEqual(labels('delegation_chart'), [
		'ui_typing.dataset_ai',
		'ui_typing.dataset_hs',
		'ui_typing.dataset_manual'
	]);
});

test('the speed and the right keys of the days share the same axis', () => {
	const { context, asked, labels, rgb } = open({ time_series: DAYS });
	context.render_charts();
	const x = {
		type: 'linear',
		grid: GRID,
		ticks: plain(context.day_ticks()),
		min: FIRST,
		max: LAST
	};
	const layout = { layout: { padding: { bottom: 0 } } };
	assert.deepEqual(asked('wpm_chart'), {
		type: 'line',
		datasets: [curve(rgb('--chart-wpm-rgb'), 0.3, 3)],
		options: options(x, { beginAtZero: true, grid: GRID }, layout)
	});
	assert.deepEqual(asked('precision_chart'), {
		type: 'line',
		datasets: [curve(rgb('--kpi-precision-rgb'), 0.3, 3)],
		options: options(x, { beginAtZero: true, min: 0, max: 100, ticks: {}, grid: PALE_GRID }, layout)
	});
	assert.deepEqual(labels('wpm_chart'), ['ui_typing.dataset_speed']);
	assert.deepEqual(labels('precision_chart'), ['ui_typing.dataset_precision']);
});

test('what was accepted is a small line, in the color of its source', () => {
	const { context, asked, rgb, drawn } = open({
		time_series: { ...DAYS, '2026-03-02': day({ chars: 1, hs_chars: 1, llm_chars: 0 }) }
	});
	context.render_charts();
	for (const [id, token] of [
		['hs_sparkline', '--kpi-hs-rgb'],
		['llm_sparkline', '--kpi-llm-rgb']
	])
		assert.deepEqual(asked(id), {
			type: 'line',
			datasets: [
				{ borderColor: `rgb(${rgb(token)})`, borderWidth: 2, tension: 0.3, pointRadius: 0 }
			],
			options: {
				responsive: true,
				maintainAspectRatio: false,
				plugins: { legend: { display: false }, tooltip: { enabled: true, callbacks: {} } },
				scales: {
					x: {
						type: 'linear',
						display: true,
						ticks: { ...plain(context.day_ticks(4)), font: { size: 10 } },
						grid: { display: false }
					},
					y: {
						display: true,
						beginAtZero: true,
						ticks: { font: { size: 10 }, maxTicksLimit: 3 },
						grid: PALE_GRID
					}
				},
				layout: { padding: 0 }
			}
		});
	const shares = drawn.hs_sparkline.data.datasets[0].data.map(({ y }) => y);
	assert.deepEqual(plain(shares), [20, 100, 20], 'a day of one character is a day');
});

/** The options of a chart of one day. */
const slots = (min, max, time, y) =>
	options({ type: 'time', min: min.toJSON(), max: max.toJSON(), time, grid: GRID }, y);
const PRECISE = { beginAtZero: false, suggestedMin: 50, max: 100, ticks: {}, grid: PALE_GRID };

test('one day is drawn hour by hour, from midnight to midnight', () => {
	const { context, asked, labels, drawn, rgb } = open({
		time_series: { '2026-03-01': day() },
		hourly_series: { '00': { c: 1 }, '09': { c: 10 }, 23: { c: 3 }, 24: { c: 9 } }
	});
	context.render_charts();
	const [start, end] = ['00:00:00', '23:59:59'].map((time) => new Date(`2026-03-01T${time}`));
	assert.deepEqual(asked('wpm_chart'), {
		type: 'line',
		datasets: [curve(rgb('--chart-wpm-rgb'), 0.3, 4)],
		options: slots(start, end, { unit: 'hour' }, { beginAtZero: true, grid: GRID })
	});
	assert.deepEqual(asked('precision_chart'), {
		type: 'line',
		datasets: [curve(rgb('--kpi-precision-rgb'), 0.3, 4)],
		options: slots(start, end, { unit: 'hour' }, PRECISE)
	});
	assert.deepEqual(labels('wpm_chart'), ['ui_typing.dataset_touches_h']);
	assert.deepEqual(labels('precision_chart'), ['ui_typing.dataset_precision']);
	const points = drawn.wpm_chart.data.datasets[0].data;
	assert.deepEqual(
		plain(points.map(({ x, y }) => [new Date(x).getHours(), y])),
		[
			[0, 1],
			[9, 10],
			[23, 3]
		],
		'a day has twenty-four hours'
	);
});

test('the last hour is drawn by slots of five minutes', () => {
	const window = { start_date: '2026-03-01', start_hour: 9, end_date: '2026-03-01', end_hour: 10 };
	const { context, asked, labels, rgb } = open({
		hour_window: window,
		minute5_series: { '2026-03-01T09:05': { c: 4 } }
	});
	context.render_charts();
	const { start, end } = context.metricsHourWindowBounds(window);
	const time = { unit: 'minute', stepSize: 5 };
	assert.deepEqual(asked('wpm_chart'), {
		type: 'line',
		datasets: [curve(rgb('--chart-wpm-rgb'), 0.2, 4)],
		options: slots(new Date(start), new Date(end), time, { beginAtZero: true, grid: GRID })
	});
	assert.deepEqual(asked('precision_chart'), {
		type: 'line',
		datasets: [curve(rgb('--kpi-precision-rgb'), 0.2, 4)],
		options: slots(new Date(start), new Date(end), time, PRECISE)
	});
	assert.deepEqual(labels('wpm_chart'), ['ui_typing.dataset_touches_5min']);
	assert.deepEqual(labels('precision_chart'), ['ui_typing.dataset_precision']);
});

test('a slot is named by its weekday, whatever the day', () => {
	const { context, drawn, read } = open({
		time_series: { '2026-03-01': day() },
		hourly_series: { '09': { c: 1 } }
	});
	context._t = (key) => (key === 'ui_typing.chart_slot_title' ? '{day}' : key);
	const names = (config) =>
		// The first of March 2026 is a Sunday.
		Array.from({ length: 7 }, (_, index) =>
			read(
				config.options.plugins.tooltip.callbacks.title([
					{ parsed: { x: new Date(2026, 2, 1 + index, 9).getTime() } }
				])
			)
		);
	const week = Array.from({ length: 7 }, (_, index) => `ui_typing.day_${index}`);
	context.render_charts();
	assert.deepEqual(names(drawn.wpm_chart), week);
	const window = { start_date: '2026-03-01', start_hour: 9, end_date: '2026-03-01', end_hour: 10 };
	context.__state = { hour_window: window, minute5_series: {} };
	vm.runInContext('Object.assign(app_state, __state)', context);
	context.render_charts();
	assert.deepEqual(names(drawn.wpm_chart), week);
});

test('a day tells its speed and its right keys once enough was typed', () => {
	const { context, elements } = open();
	context.get_source_mode_flags = () => ({ show_hs: true, show_llm: true });
	assert.equal(context.day_speed({ wpm_chars: 10, time_ms: MINUTE }), 2);
	assert.equal(context.day_speed({ wpm_chars: 9, time_ms: MINUTE }), null);
	assert.equal(context.day_speed({ wpm_chars: 10, time_ms: 0 }), null);
	assert.equal(context.day_speed({ wpm_chars: 60, time_ms: 1 }), 720000);
	const key = context.pause_thresh_to_bucket_key(5000);
	const keys = (daily_chars, errors, more) =>
		context.day_precision({ daily_chars, daily_e_buckets: { [key]: errors }, ...more });
	elements.set('pause_threshold', { value: '5000' });
	assert.equal(keys(10, 1), 90);
	assert.equal(keys(1, 0), 100);
	assert.equal(keys(10, 8), 20, 'the least that is still told');
	assert.equal(keys(10, -5), 100, 'no count goes above all');
	assert.equal(keys(1000, 801), null);
	assert.equal(keys(0, 0, { hs_chars: 5 }), null);
	// What was written for the user is right, less what triggered it.
	assert.equal(keys(10, 2, { hs_chars: 7, hs_input_chars: 2 }), (13 / 15) * 100);
	assert.equal(keys(10, 2, { llm_chars: 7, llm_input_chars: 2 }), (13 / 15) * 100);
	assert.equal(keys(10, 2, { hs_chars: 1, hs_input_chars: 2 }), 80);
	elements.delete('pause_threshold');
	assert.equal(keys(10, 1), 90, 'without its slider, a pause is five seconds');
});

test('the maps say what they show, and count the days that were typed in', () => {
	const { context, read } = open();
	const maps = {};
	context.write_map = (container, words, drawing) =>
		(maps[words.id] = { container, words, drawing });
	context.show_latest_weeks = (container) => (maps.latest = container);
	context.draw_calendar = (days) => plain(days);
	context.draw_week_hours = (matrix) => plain(matrix);
	context.matches_typing_app_selection = () => true;
	const today = context.get_local_date_string();
	const last = context.metricsLocalDayOrdinal(new Date());
	const ago = (days) => context.formatMetricsDateKey(context.shiftMetricsDay(last, -days));
	context.metrics_manifest = {
		[ago(364)]: { Mail: { chars: 1 } },
		[ago(365)]: { Mail: { chars: 50 } },
		[ago(1)]: { Mail: {}, Web: { chars: 0 } },
		[today]: {
			_sys: { chars: 0, hourly: { '09': { c: 99 } } },
			Mail: { chars: 2, hourly: { '09': { c: 4 }, x: { c: 9 }, y: null } }
		}
	};
	context.__state = { today_live_data: null };
	vm.runInContext('Object.assign(app_state, __state)', context);
	for (const id of ['date_start', 'date_end']) context.document.getElementById(id).value = today;
	context._render_activity_calendar();
	context._render_hour_weekday_heatmap();
	const { activity_calendar: year, hour_weekday: week } = maps;
	assert.deepEqual(
		['title', 'subtitle', 'note'].map((part) => read(year.words[part])),
		[
			'ui_typing.calendar_title',
			'ui_typing.calendar_subtitle',
			'2 ui_typing.calendar_active_days · 3 ui_typing.calendar_chars'
		]
	);
	assert.deepEqual(year.drawing, { [ago(364)]: 1, [ago(1)]: 0, [today]: 2 });
	assert.deepEqual(
		['title', 'subtitle', 'note'].map((part) => read(week.words[part])),
		[
			'ui_typing.heatmap_hour_title',
			'ui_typing.heatmap_hour_subtitle',
			'4 ui_typing.heatmap_hour_total'
		]
	);
	assert.equal(week.words.from, ' data-figure-of="data: sum of the cells"');
	assert.deepEqual(
		[week.drawing.length, ...new Set(week.drawing.map((hours) => hours.length))],
		[7, 24]
	);
	// What is typed today joins the map while today is in the range, its last day included.
	context.matches_typing_app_selection = (name) => ['Mail', '~Own', '_sys'].includes(name);
	const typed = (c) => ({ hourly: { '09': { c } } });
	context.__state = { today_live_data: { Mail: typed(1), '~Own': typed(2), _sys: typed(3) } };
	vm.runInContext('Object.assign(app_state, __state)', context);
	context._render_hour_weekday_heatmap();
	assert.equal(read(maps.hour_weekday.words.note), '10 ui_typing.heatmap_hour_total');
});

test('the small lines name four days at most', () => {
	const time_series = Object.fromEntries(
		Array.from({ length: 21 }, (_, index) => [
			`2026-03-${String(index + 1).padStart(2, '0')}`,
			day()
		])
	);
	const { context, asked } = open({ time_series });
	context.render_charts();
	const { stepSize } = asked('hs_sparkline').options.scales.x.ticks;
	assert.equal(stepSize / (24 * 60 * MINUTE), 5);
});

test('a pause of one minute is said in minutes', () => {
	const { context, elements, read } = open();
	context._t = () => 'thresh:{thresh};';
	const said = (value) => {
		elements.set('pause_threshold', { value });
		context._fill_precision_info();
		const { innerHTML } = context.document.getElementById('precision_info');
		return /thresh:([^;]*);/.exec(read(innerHTML))[1];
	};
	assert.deepEqual(['59999', '60000'].map(said), ['59.999 s', '1 min']);
});

test('the errors of a slot are the ones of the pause chosen', () => {
	const window = { start_date: '2026-03-01', start_hour: 9, end_date: '2026-03-01', end_hour: 10 };
	for (const [state, slot] of [
		[{ time_series: { '2026-03-01': day() } }, 'hourly_series/09'],
		[{ hour_window: window }, 'minute5_series/2026-03-01T09:05']
	]) {
		const { context, drawn, elements } = open();
		const key = (pause) => context.pause_thresh_to_bucket_key(pause);
		assert.notEqual(key(1000), key(5000));
		const [series, name] = slot.split('/');
		const share = (pause, e_buckets) => {
			elements.set('pause_threshold', { value: pause });
			context.__state = { ...state, [series]: { [name]: { c: 10, e_buckets } } };
			vm.runInContext('Object.assign(app_state, __state)', context);
			context.render_charts();
			return drawn.precision_chart.data.datasets[0].data[0].y;
		};
		const errors = { [key(1000)]: 1, [key(5000)]: 4 };
		assert.deepEqual([share('1000', errors), share('5000', errors)], [90, 60], series);
		assert.equal(share('1000', { [key(1000)]: -5 }), 100, 'no count goes above all');
	}
});

test('today is drawn until the hour after this one', () => {
	for (const [hour, end] of [
		[5, 6],
		[22, 23],
		[23, 23]
	]) {
		const { context, drawn } = open({
			time_series: { '2026-03-01': day() },
			hourly_series: { '00': { c: 1 } }
		});
		context.get_local_date_string = () => '2026-03-01';
		context.Date = class extends Date {
			constructor(...given) {
				super(...(given.length ? given : [new Date(2026, 2, 1, hour, 30).getTime()]));
			}
		};
		context.render_charts();
		for (const id of ['wpm_chart', 'precision_chart'])
			assert.equal(
				new Date(drawn[id].options.scales.x.max).getTime(),
				new Date(2026, 2, 1, end, 59, 59).getTime(),
				`${id} at ${hour} h`
			);
	}
});
