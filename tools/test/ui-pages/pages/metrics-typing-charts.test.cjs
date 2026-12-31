// tools/test/ui-pages/pages/metrics-typing-charts.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Charts Test
 * DESCRIPTION:
 * What the typing window gives its drawing library: the points of each chart for
 * several days, one day and the last hour, the words of its tooltips, and the
 * two maps of the year and of the week.
 *
 * ROOT CAUSE ENCODED:
 * A chart shows no error when its points are wrong. A day counted twice, a slot
 * of another hour or an error rate over 100 % is only seen in what it is given.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-typing-charts');
const CANVASES = [
	...['delegation_chart', 'wpm_chart', 'precision_chart'],
	...['hs_sparkline', 'llm_sparkline']
];
const MAPS = ['activity_calendar_container', 'hour_weekday_heatmap_container'];
const TITLES = ['wpm_chart_title', 'precision_chart_title'];
const TODAY = '2026-03-04';
/** The last hour, taken just after midnight. */
const WINDOW = { start_date: '2026-03-03', start_hour: 23, end_date: TODAY, end_hour: 0 };
const plain = (value) => JSON.parse(JSON.stringify(value));
const day = (text) => Date.parse(`${text}T00:00:00Z`);
const local = (text) => new Date(text).toJSON();

/** A drawing library that keeps what each canvas was given. */
function library() {
	const drawn = {};
	const calls = [];
	class Chart {
		constructor(canvas, config) {
			this.canvas = canvas;
			this.config = config;
			drawn[canvas] = config;
		}
		destroy() {
			calls.push(['destroy', this.canvas]);
		}
		resetZoom() {
			calls.push(['reset', this.canvas]);
		}
	}
	Chart.register = () => {};
	Chart._adapters = { _date: { override: () => {} } };
	Chart.defaults = {};
	return { Chart, drawn, calls };
}

/** What other scripts of the window define, each answering in the simplest way. */
function collaborators(maps, options) {
	const { hs = false, llm = false } = options;
	return {
		get_source_mode_flags: () => ({ show_hs: hs, show_llm: llm }),
		pause_thresh_to_bucket_key: (ms) => `b${ms}`,
		info_help: (tip) => `help(${tip})`,
		format_number_plain: (value) => `n${value}`,
		number_text: (value) => `N${value}`,
		number_locale: () => 'en-GB',
		tooltipTitleCallback: () => 'daily',
		draw_in_view: (view, id, draw) => draw(),
		get_local_date_string: () => TODAY,
		matches_typing_app_selection: (name) => name !== 'Hidden',
		metricsManifestLabel: (key) => key.replace(/^enc:/, ''),
		draw_calendar: (days, words) => ({ days, words }),
		draw_week_hours: (matrix, words) => ({ matrix, words }),
		write_map: (container, words, drawing) => (maps[words.id] = { container, words, drawing }),
		show_latest_weeks: (container) => (maps.latest = container)
	};
}

/** The scripts of the charts in a page. */
function page(options = {}) {
	const { state = {}, manifest, missing = [], fields = {}, strings, now, chart = true } = options;
	const { Chart, drawn, calls } = library();
	const elements = Object.fromEntries(
		[...CANVASES, ...MAPS, ...TITLES, 'precision_info']
			.filter((id) => !missing.includes(id))
			.map((id) => [id, { id, getContext: () => id }])
	);
	for (const [id, value] of Object.entries(fields)) elements[id] = { value };
	const maps = {};
	const context = withMutant({
		Intl,
		document: { documentElement: {}, getElementById: (id) => elements[id] ?? null },
		getComputedStyle: () => ({
			getPropertyValue: (token) => options.colors?.[token] ?? ' 1, 2, 3 '
		}),
		app_state: {
			time_series: {},
			hourly_series: {},
			minute5_series: {},
			hour_window: null,
			...state
		},
		...Object.fromEntries(
			['delegation_chart', 'wpm_chart', 'precision_chart', 'hs_sparkline', 'llm_sparkline'].map(
				(name) => [`${name}_instance`, null]
			)
		),
		...collaborators(maps, options),
		...(chart && { Chart })
	});
	context.window = { metrics_manifest: manifest, _i18n_strings: strings };
	vm.createContext(context);
	if (now)
		vm.runInContext(
			`Date = class extends Date { constructor(...given) { super(...(given.length ? given : ['${now}'])); } };`,
			context
		);
	for (const file of [
		'metrics_calendar.js',
		'metrics_typing/time_axis.js',
		'metrics_typing/charts.js'
	])
		vm.runInContext(fs.readFileSync(shared('ui', ...file.split('/')), 'utf8'), context, {
			filename: file
		});
	return { context, drawn, calls, elements, maps };
}

/** The points of a chart's dataset, in this realm. */
const points = (config, index = 0) => plain(config.data.datasets[index].data);
const tooltip = (config) => config.options.plugins.tooltip.callbacks;
const said = (config, y, label) => tooltip(config).label({ parsed: { y }, dataset: { label } });

/** A day of the series. */
const typed = (more = {}) => ({
	chars: 100,
	hs_chars: 20,
	llm_chars: 10,
	daily_chars: 70,
	wpm_chars: 500,
	time_ms: 60000,
	daily_e_buckets: { b5000: 7 },
	...more
});

const DAYS = {
	'2026-03-03': typed(),
	'2026-03-01': typed({ chars: 10, hs_chars: 8, llm_chars: 8, wpm_chars: 9 }),
	'2026-03-02': typed({ chars: 0, hs_chars: 0, llm_chars: 0, daily_chars: 0, time_ms: 0 })
};

test('several days: who wrote what, in the order of the days', () => {
	const { context, drawn, elements } = page({ state: { time_series: DAYS } });
	context.render_charts();
	const at = (text, y) => ({ x: `${text}T00:00:00.000Z`, y });
	const { delegation_chart: chart } = drawn;
	assert.deepEqual(points(chart, 2), [
		at('2026-03-01', 0),
		at('2026-03-02', 0),
		at('2026-03-03', 70)
	]);
	assert.deepEqual(
		points(chart, 1).map(({ y }) => y),
		[8, 0, 20]
	);
	assert.deepEqual(
		points(chart, 0).map(({ y }) => y),
		[8, 0, 10]
	);
	const { x } = chart.options.scales;
	assert.deepEqual([x.min, x.max], [day('2026-03-01'), day('2026-03-03')]);
	assert.equal(said(chart, 12.4, 'Me'), 'Me : n12 ui_typing.unit_keystrokes');
	// A day without a key has no share, a day with too few words no speed.
	assert.deepEqual(points(drawn.hs_sparkline), [at('2026-03-01', 80), at('2026-03-03', 20)]);
	assert.deepEqual(points(drawn.llm_sparkline), [at('2026-03-01', 80), at('2026-03-03', 10)]);
	assert.deepEqual(points(drawn.wpm_chart), [at('2026-03-03', 100)]);
	assert.equal(said(drawn.wpm_chart, 99.6), 'ui_typing.dataset_speed : n100 ui_typing.unit_mpm');
	assert.deepEqual(points(drawn.precision_chart), [at('2026-03-01', 90), at('2026-03-03', 90)]);
	assert.equal(drawn.precision_chart.options.scales.y.ticks.callback(50), '50%');
	assert.equal(drawn.hs_sparkline.options.scales.y.ticks.callback(50), 'n50%');
	for (const id of ['wpm_chart', 'precision_chart'])
		assert.deepEqual(
			[drawn[id].options.scales.x.min, drawn[id].options.scales.x.max],
			[x.min, x.max],
			`${id} has the bounds of the first chart`
		);
	assert.equal(elements.wpm_chart_title.textContent, 'ui_typing.h3_speed');
	assert.equal(elements.precision_chart_title.textContent, 'ui_typing.h3_precision');
});

test('the words of the tooltips are those of the language', () => {
	const strings = {
		'ui_typing.chart_accuracy': '{value} right',
		'ui_typing.chart_accepted': '{value} taken'
	};
	const { context, drawn } = page({ state: { time_series: DAYS }, strings });
	context.render_charts();
	assert.equal(said(drawn.precision_chart, 90.2), 'n90 right');
	assert.equal(said(drawn.hs_sparkline, 19.7), 'n20 taken');
});

test('no day at all draws empty charts without bounds', () => {
	const { context, drawn } = page();
	context.render_charts();
	for (const id of ['delegation_chart', 'wpm_chart', 'precision_chart']) {
		const { min, max } = drawn[id].options.scales.x;
		assert.deepEqual([points(drawn[id]), min, max], [[], undefined, undefined], id);
	}
});

test('drawing again removes the former charts, and a zoom is reset by its name', () => {
	for (const state of [
		{ time_series: DAYS },
		{ time_series: { [TODAY]: typed() } },
		{ time_series: DAYS, hour_window: WINDOW }
	]) {
		const { context, calls } = page({ state });
		context.render_charts();
		assert.deepEqual(calls, []);
		context.render_charts();
		assert.deepEqual(calls.map(([, id]) => id).sort(), [...CANVASES].sort());
		calls.length = 0;
		for (const id of ['delegation', 'wpm', 'precision', 'other']) context.reset_chart_zoom(id);
		assert.deepEqual(
			calls,
			['delegation_chart', 'wpm_chart', 'precision_chart'].map((id) => ['reset', id])
		);
	}
	const { context, calls } = page();
	for (const id of ['delegation', 'wpm', 'precision']) context.reset_chart_zoom(id);
	assert.deepEqual(calls, [], 'nothing to reset before the first drawing');
});

test('a page without a canvas, a title or the library draws the rest', () => {
	for (const state of [
		{ time_series: DAYS },
		{ time_series: { [TODAY]: typed() } },
		{ hour_window: WINDOW }
	]) {
		const { context, drawn, maps } = page({ state, missing: [...CANVASES, ...TITLES, ...MAPS] });
		context.render_charts();
		assert.deepEqual([drawn, maps], [{}, {}]);
	}
	const { context, elements, drawn } = page({ chart: false });
	context.render_charts();
	assert.deepEqual(drawn, {});
	assert.ok(elements.precision_info.innerHTML, 'the help keeps its name');
});

test('a color the stylesheet does not declare stops the drawing', () => {
	const { context } = page({ colors: { '--kpi-hs-rgb': '' } });
	assert.throws(() => context.render_charts(), /--kpi-hs-rgb is not an « r, g, b » triple: ""/);
});

test('the right keys of a day count the errors under the pause, and what was written for you', () => {
	const full = typed({ hs_input_chars: 5, llm_input_chars: 20 });
	const right = (options, d = full) => page(options).context.day_precision(d);
	assert.equal(right({}), 90);
	assert.equal(right({ fields: { pause_threshold: '200' } }), 100, 'no error under that pause');
	assert.equal(right({ fields: { pause_threshold: 'x' } }), 90);
	assert.equal(right({ hs: true }), ((85 - 7) / 85) * 100);
	assert.equal(right({ llm: true }), 90, 'never less than nothing was written');
	assert.equal(right({ hs: true, llm: true }, typed()), 93);
	const bare = { daily_chars: 10 };
	assert.equal(right({ hs: true, llm: true }, bare), 100);
	assert.equal(right({}, {}), null);
	assert.equal(right({}, typed({ daily_e_buckets: { b5000: 60 } })), null, 'too few to tell');
});

test('the help of the precision says the pause in the unit that reads best', () => {
	const strings = { 'ui_typing.tooltip_precision_formula': 'within {thresh}' };
	for (const [value, words] of [
		['500', '0.5\u00a0s'],
		['120000', '2\u00a0min'],
		['99999000', 'ui_typing.precision_no_filter'],
		['', '5\u00a0s']
	]) {
		const { context, elements } = page({ strings, fields: { pause_threshold: value } });
		context._fill_precision_info();
		assert.equal(elements.precision_info.innerHTML, `help(within ${words})`);
	}
	const { context, elements } = page({ strings });
	context._fill_precision_info();
	assert.equal(elements.precision_info.innerHTML, 'help(within 5\u00a0s)');
});

const SLOT_WORDS = {
	'ui_typing.chart_slot_title': '{day} {date} at {time}',
	'ui_typing.day_2': 'Tuesday',
	'ui_typing.day_3': 'Wednesday',
	'ui_typing.chart_accuracy': '{value} right'
};

test('one day is drawn hour by hour', () => {
	const hourly_series = {
		'09': { c: 40, e_buckets: { b5000: 10 } },
		10: { c: 0 },
		14: { c: 10 },
		15: { c: 2, e_buckets: { b5000: 5 } }
	};
	const state = { time_series: { [TODAY]: typed() }, hourly_series };
	const { context, drawn, elements } = page({
		state,
		strings: SLOT_WORDS,
		now: `${TODAY}T16:20:00`
	});
	context.render_charts();
	const at = (hour, y) => ({ x: local(`${TODAY}T${hour}:30:00`), y });
	const { wpm_chart: activity, precision_chart: precision } = drawn;
	assert.deepEqual(points(activity), [at('09', 40), at('14', 10), at('15', 2)]);
	assert.deepEqual(points(precision), [at('09', 75), at('14', 100), at('15', 0)]);
	assert.equal(elements.wpm_chart_title.textContent, 'ui_typing.h3_activity_hourly');
	assert.equal(elements.precision_chart_title.textContent, 'ui_typing.h3_precision_hourly');
	for (const { options } of [activity, precision]) {
		const { min, max } = options.scales.x;
		assert.deepEqual(
			[plain(min), plain(max)],
			[local(`${TODAY}T00:00:00`), local(`${TODAY}T17:59:59`)],
			'today ends one hour after now'
		);
	}
	const slot = [{ parsed: { x: new Date(`${TODAY}T14:30:00`).getTime() } }];
	assert.equal(tooltip(activity).title(slot), 'Wednesday 04/03 at 14');
	assert.equal(
		said(activity, 9.6),
		'ui_typing.lbl_activity\u00a0: n10\u00a0ui_typing.unit_keystrokes'
	);
	assert.equal(said(precision, 75.4), 'n75 right');
	assert.equal(precision.options.scales.y.ticks.callback(75), '75%');
});

test('a day of the past is drawn to its end, at the pause of the slider', () => {
	const hourly_series = { '09': { c: 40, e_buckets: { b5000: 10, b200: 4 } } };
	const { context, drawn } = page({
		state: { time_series: { '2026-03-01': typed() }, hourly_series },
		fields: { pause_threshold: '200' }
	});
	context.render_charts();
	for (const id of ['wpm_chart', 'precision_chart'])
		assert.equal(plain(drawn[id].options.scales.x.max), local('2026-03-01T23:59:59'), id);
	assert.equal(points(drawn.precision_chart)[0].y, 90);
});

test('the last hour is drawn in slots of five minutes, across midnight', () => {
	const minute5_series = {
		'2026-03-04T00:05': { c: 10, e_buckets: { b5000: 20 } },
		'2026-03-03T23:55': { c: 8, e_buckets: { b5000: 2 } },
		'2026-03-03T22:55': { c: 99 },
		'2026-03-04T00:10': { c: 0 },
		'2026-03-04T00:15': { c: 5 }
	};
	const { context, drawn, elements } = page({
		state: { time_series: DAYS, hour_window: WINDOW, minute5_series },
		strings: SLOT_WORDS
	});
	context.render_charts();
	const at = (text, y) => ({ x: local(`${text}:00`), y });
	const { wpm_chart: activity, precision_chart: precision } = drawn;
	assert.deepEqual(points(activity), [
		at('2026-03-03T23:55', 8),
		at('2026-03-04T00:05', 10),
		at('2026-03-04T00:15', 5)
	]);
	assert.deepEqual(
		points(precision).map(({ y }) => y),
		[75, 0, 100]
	);
	assert.equal(elements.wpm_chart_title.textContent, 'ui_typing.chart_title_activity_5min');
	assert.equal(elements.precision_chart_title.textContent, 'ui_typing.chart_title_precision_5min');
	const { min, max } = activity.options.scales.x;
	assert.ok(min < max);
	assert.deepEqual([precision.options.scales.x.min, precision.options.scales.x.max], [min, max]);
	const slot = [{ parsed: { x: new Date('2026-03-03T23:55:00').getTime() } }];
	assert.equal(tooltip(activity).title(slot), 'Tuesday 03/03 at 23:55');
	assert.equal(
		said(activity, 8),
		'ui_typing.lbl_activity\u00a0: n8\u00a0ui_typing.unit_keystrokes'
	);
	assert.equal(said(precision, 75), 'n75 right');
	assert.equal(precision.options.scales.y.ticks.callback(75), '75%');
});

test('a pause that cannot be read is five seconds, whatever the period', () => {
	const slot = { c: 10, e_buckets: { b5000: 1 } };
	for (const state of [
		{ time_series: { [TODAY]: typed() }, hourly_series: { '09': slot } },
		{ hour_window: WINDOW, minute5_series: { [`${TODAY}T00:05`]: slot } }
	]) {
		const { context, drawn } = page({ state, fields: { pause_threshold: 'x' } });
		context.render_charts();
		assert.deepEqual(
			points(drawn.precision_chart).map(({ y }) => y),
			[90]
		);
	}
});

const MANIFEST = {
	'2026-03-04': { 'enc:Mail': { chars: 5, hourly: { '09': { c: 3 } } } },
	'2026-03-03': {
		'enc:Mail': { chars: 7, hourly: { '09': { c: 4 }, 10: {}, x: { c: 9 } } },
		'enc:Hidden': { chars: 1, hourly: { '09': { c: 50 } } },
		'enc:Empty': {},
		_sys: { chars: 0, hourly: { '09': { c: 60 } } },
		_system: { hourly: { '09': { c: 70 } } }
	},
	'2025-02-01': { 'enc:Mail': { chars: 1000, hourly: { '09': { c: 1 } } } },
	'2026-03-02': null
};

test('the year shows every day of the last twelve months, today still being written', () => {
	const { context, maps } = page({
		manifest: MANIFEST,
		state: { today_live_data: { Mail: { chars: 2 } } },
		now: `${TODAY}T12:00:00`
	});
	context.render_charts();
	const { words, drawing, container } = maps.activity_calendar;
	assert.deepEqual(plain(drawing.days), { '2026-03-04': 7, '2026-03-03': 8, '2026-03-02': 0 });
	assert.equal(words.note, '2 ui_typing.calendar_active_days · N15 ui_typing.calendar_chars');
	assert.equal(drawing.words(8), 'n8 ui_typing.calendar_chars');
	assert.equal(drawing.words(0), 'ui_typing.calendar_no_keystrokes');
	assert.equal(maps.latest, container);
	const { context: empty, maps: none } = page();
	empty.render_charts();
	assert.deepEqual(plain(none.activity_calendar.drawing.days), {});
});

/** The cells of the week that count something, as [weekday from Monday, hour, count]. */
function cells(options) {
	const { context, maps } = page({ manifest: MANIFEST, ...options });
	context.render_charts();
	const { matrix, words } = maps.hour_weekday.drawing;
	const found = plain(matrix).flatMap((hours, weekday) =>
		hours.flatMap((count, hour) => (count ? [[weekday, hour, count]] : []))
	);
	return { found, words, note: maps.hour_weekday.words.note };
}

test('the week adds up the chosen days and applications, hour by hour', () => {
	const all = cells({});
	// A Tuesday, a Wednesday and the Saturday of last year.
	assert.deepEqual(all.found, [
		[1, 9, 4],
		[2, 9, 3],
		[5, 9, 1]
	]);
	assert.equal(all.note, 'N8 ui_typing.heatmap_hour_total');
	assert.equal(all.words(3), 'n3 ui_typing.heatmap_hour_chars_abbrev');
	assert.equal(all.words(0), 'ui_typing.heatmap_hour_no_keystrokes');
	const live = { today_live_data: { Mail: { hourly: { 11: { c: 6 } } } } };
	const within = (start, end) =>
		cells({ state: live, fields: { date_start: start, date_end: end } }).found;
	assert.deepEqual(within('2026-03-01', '2026-03-03'), [[1, 9, 4]]);
	assert.deepEqual(within('2026-03-04', ''), [
		[2, 9, 3],
		[2, 11, 6]
	]);
	assert.deepEqual(within('2026-03-05', '2026-03-06'), []);
	assert.equal(cells({ manifest: undefined }).found.length, 0);
});

run();
