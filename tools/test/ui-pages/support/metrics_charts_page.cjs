// tools/test/ui-pages/support/metrics_charts_page.cjs

/**
 * ==============================================================================
 * MODULE: Typing Charts Page Harness
 * DESCRIPTION:
 * Runs the scripts of the typing charts with a drawing library that keeps what
 * each canvas was asked, and answers which view asked for each drawing.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');

const CHARTS = [
	'delegation_chart',
	'wpm_chart',
	'precision_chart',
	'hs_sparkline',
	'llm_sparkline'
];
const PLACES = [
	'activity_calendar_container',
	'hour_weekday_heatmap_container',
	'wpm_chart_title',
	'precision_chart_title',
	'precision_info'
];
const SCRIPTS = ['metrics_calendar.js', 'metrics_typing/time_axis.js', 'metrics_typing/charts.js'];
/** One hue per series, so that no chart can wear another's unseen. */
const HUES = {
	'--kpi-llm-rgb': '1, 1, 1',
	'--kpi-hs-rgb': '2, 2, 2',
	'--kpi-delegation-rgb': '3, 3, 3',
	'--chart-wpm-rgb': '4, 4, 4',
	'--kpi-precision-rgb': '5, 5, 5'
};

/** A value without its functions, in the test's own realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/**
 * Loads the charts.
 * @param {object} [options] state: over app_state; fields: values by id; now: the
 *   clock; manifest; hs, llm: the sources counted.
 * @returns {object} context, drawn (config by canvas), views, maps.
 */
function loadCharts({ state, fields = {}, now, manifest, hs = false, llm = false } = {}) {
	const drawn = {};
	const views = [];
	const maps = {};
	const elements = Object.fromEntries([
		...CHARTS.map((id) => [id, { getContext: (kind) => (kind === '2d' ? id : null) }]),
		...PLACES.map((id) => [id, { id }]),
		...Object.entries(fields).map(([id, value]) => [id, { value }])
	]);
	class Chart {
		constructor(canvas, config) {
			drawn[canvas] = config;
		}
		destroy() {}
	}
	Object.assign(Chart, { register() {}, defaults: {}, _adapters: { _date: { override() {} } } });
	const context = vm.createContext({
		Intl,
		Chart,
		document: { documentElement: {}, getElementById: (id) => elements[id] ?? null },
		getComputedStyle: () => ({ getPropertyValue: (token) => ` ${HUES[token] ?? ''}` }),
		app_state: {
			time_series: {},
			hourly_series: {},
			minute5_series: {},
			hour_window: null,
			...state
		},
		...Object.fromEntries(CHARTS.map((id) => [`${id}_instance`, null])),
		get_source_mode_flags: () => ({ show_hs: hs, show_llm: llm }),
		pause_thresh_to_bucket_key: (ms) => `b${ms}`,
		info_help: (tip) => tip,
		format_number_plain: String,
		number_text: String,
		number_locale: () => 'en-GB',
		tooltipTitleCallback: () => '',
		draw_in_view(view, id, draw) {
			views.push(`${view}/${id}`);
			draw();
		},
		get_local_date_string: () => (now || '').slice(0, 10),
		matches_typing_app_selection: (name) => name !== 'Hidden',
		metricsManifestLabel: (key) => key.replace(/^enc:/, ''),
		draw_calendar: (days) => ({ days }),
		draw_week_hours: (matrix) => ({ matrix }),
		write_map: (_, words, drawing) => (maps[words.id] = { words, ...drawing }),
		show_latest_weeks() {}
	});
	context.window = { metrics_manifest: manifest };
	if (now)
		vm.runInContext(
			`Date = class extends Date { constructor(...given) { super(...(given.length ? given : ['${now}'])); } };`,
			context
		);
	for (const name of SCRIPTS) {
		const filename = shared('ui', ...name.split('/'));
		vm.runInContext(fs.readFileSync(filename, 'utf8'), context, { filename });
	}
	return { context, drawn, views, maps };
}

module.exports = { CHARTS, loadCharts, plain };
