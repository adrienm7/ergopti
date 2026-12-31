// tools/test/test-metrics-manifest-contract.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Manifest Payload Contract Test
 * DESCRIPTION:
 * Executes the real Typing and Apps manifest consumers against a payload built
 * from the shared schema. Structured reader fields must drive non-empty error,
 * burst, session, and modifier-hold results without transport-only aliases.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');

const root = path.resolve(__dirname, '..', '..');
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');
const contract = JSON.parse(
	read('apps/ergoptia/src/common/metrics/data/metrics_manifest_contract.json')
);
const typingSource = read(repoPaths.rel('lab.ui', 'metrics_typing/data.js'));
const appsSource = read(repoPaths.rel('lab.ui', 'metrics_apps/state.js'));
const plain = (value) => JSON.parse(JSON.stringify(value));

function extractFunction(source, name) {
	const start = source.indexOf(`function ${name}(`);
	assert.notStrictEqual(start, -1, `${name} must exist`);
	const bodyStart = source.indexOf('{', start);
	let depth = 0;
	let quote = null;
	let escaped = false;
	let lineComment = false;
	let blockComment = false;
	for (let i = bodyStart; i < source.length; i++) {
		const ch = source[i];
		const next = source[i + 1];
		if (lineComment) {
			if (ch === '\n') lineComment = false;
			continue;
		}
		if (blockComment) {
			if (ch === '*' && next === '/') {
				blockComment = false;
				i++;
			}
			continue;
		}
		if (quote) {
			if (escaped) escaped = false;
			else if (ch === '\\') escaped = true;
			else if (ch === quote) quote = null;
			continue;
		}
		if (ch === '/' && next === '/') {
			lineComment = true;
			i++;
			continue;
		}
		if (ch === '/' && next === '*') {
			blockComment = true;
			i++;
			continue;
		}
		if (ch === "'" || ch === '"' || ch === '`') {
			quote = ch;
			continue;
		}
		if (ch === '{') depth++;
		else if (ch === '}' && --depth === 0) return source.slice(start, i + 1);
	}
	assert.fail(`unterminated ${name} function`);
}

function compileFunction(source, name, context) {
	return vm.runInNewContext(`(${extractFunction(source, name)})`, context, {
		filename: `${name}.js`
	});
}

const appFields = contract.app_entry;
for (const field of [
	'burst_length_buckets',
	'session_durations',
	'hourly',
	'hourly_min5',
	'kc_hold'
]) {
	assert.ok(Object.hasOwn(appFields, field), `shared contract must declare ${field}`);
}
assert.deepStrictEqual(
	Object.keys(appFields.kc_hold.item_fields),
	['s', 'n', 'm', 'tap', 'hold'],
	'the shared contract must retain the exact modifier-hold vocabulary'
);

const appEntry = {
	chars: 30,
	time: 60_000,
	app_time_ms: 60_000,
	burst_count_total: 5,
	burst_max_cpm: 200,
	burst_max_chars: 10,
	burst_length_buckets: { short: 3, medium: 1, long: 4 },
	session_count_total: 4,
	session_longest_ms: 2000,
	session_longest_chars: 20,
	session_total_active_ms: 4000,
	session_durations: [500, 1000, 750, 2000],
	kc_hold: {
		16: { s: 1000, n: 5, m: 400, tap: 3, hold: 2 }
	},
	hourly: {
		'09': { c: 30, e: 5, em: 3, es: 2, e_buckets: { 250: 4, 500: 2, 1000: 4 } }
	},
	hourly_min5: {
		'09:00': { c: 15, e: 3, es: 2, e_buckets: { 250: 3, 500: 3 } }
	}
};
const manifest = {
	'2025-05-01': {
		'editor.exe': appEntry,
		_system: {
			locked_ms: 44,
			sleep_ms: 55,
			awake_ms: 66,
			passive_count: 77,
			wifi_changes: 11,
			space_switches: 22,
			audio_muted_ms: 33,
			night_wake_count: 88,
			battery_sum: 180,
			battery_count: 3,
			battery_min: 40,
			battery_max: 80
		}
	}
};

// Execute the page's real cache owner and helpers as well as the aggregation
// entry point; extracting the wrapper alone would omit its lifecycle state.
const appsContext = vm.createContext({ window: { ManifestData: manifest } });
vm.runInContext(read(repoPaths.rel('lab.ui', 'host_bridge.js')), appsContext);
vm.runInContext(
	read(repoPaths.rel('lab.ui', '_generated/metrics_general_category_aliases.js')),
	appsContext
);
vm.runInContext(read(repoPaths.rel('lab.ui', '_generated/metrics_app_categories.js')), appsContext);
vm.runInContext(read(repoPaths.rel('lab.ui', 'metrics_calendar.js')), appsContext);
const manifestKeys = repoPaths.rel('lab.ui', 'metrics_manifest_keys.js');
vm.runInContext(read(manifestKeys), appsContext, { filename: path.join(root, manifestKeys) });
const manifestKeyVectors = JSON.parse(
	read('apps/ergoptia/src/common/tests/corpus/keystats/manifest_key_vectors.json')
);
for (const vector of manifestKeyVectors) {
	assert.strictEqual(appsContext.metricsManifestKey(vector.label), vector.key);
	assert.strictEqual(appsContext.metricsManifestLabel(vector.key), vector.label);
}

for (const [name, key] of [
	['_system', '~_system'],
	['_sys', '~_sys'],
	['~a', '~~a'],
	['a~', 'a~'],
	['', '']
]) {
	assert.strictEqual(appsContext.metricsManifestKey(name), key);
	assert.strictEqual(appsContext.metricsManifestLabel(key), name);
}

require('./support/theme-tokens.cjs').installThemeTokens(appsContext);
vm.runInContext(read(repoPaths.rel('lab.ui', 'metrics_apps/helpers.js')), appsContext);
vm.runInContext(appsSource, appsContext);

// A system KPI this host cannot measure reads « — » and its reason; a count
// from any device (an imported ledger) still shows, and a measured zero stays 0.
appsContext.window._i18n_strings = {
	'platform_reason.desktop_changes_need_workspace_interface': 'X11 only',
	'ui_apps.kpi_space_switches': 'switches'
};
const unmeasuredReading = (count, reason) =>
	JSON.stringify(appsContext.systemKpiReading(count, reason, 'ui_apps.kpi_space_switches'));
assert.strictEqual(
	unmeasuredReading(0, 'platform_reason.desktop_changes_need_workspace_interface'),
	JSON.stringify({ value: '—', detail: 'X11 only' })
);
assert.strictEqual(
	unmeasuredReading(3, 'platform_reason.desktop_changes_need_workspace_interface'),
	JSON.stringify({ value: '3', detail: 'switches' })
);
assert.strictEqual(unmeasuredReading(0, undefined), JSON.stringify({ value: '0', detail: '—' }));
assert.ok(
	/systemKpiReading\(\s*system\.space_switches,\s*\(window\.metricsUnmeasured \|\| \{\}\)\.space_switches/.test(
		read(repoPaths.rel('lab.ui', 'metrics_apps/cards.js'))
	),
	'the desktop-change card must read through systemKpiReading and the host unmeasured map'
);
delete appsContext.window._i18n_strings;
vm.runInContext(
	"currentSelectedDate = '2025-05-01'; currentPeriod = 'all'; currentCountAwake = true;",
	appsContext
);
const appsResult = appsContext.getAggregatedData();
assert.strictEqual(appsResult.rich.time.passive_locked_ms, 44);
assert.strictEqual(appsResult.rich.time.passive_sleep_ms, 55);
assert.strictEqual(appsResult.rich.time.awake_ms, 66);
assert.strictEqual(appsResult.rich.system.battery_sum, 180);
assert.strictEqual(appsResult.rich.system.battery_count, 3);
assert.strictEqual(appsResult.rich.system.battery_min, 40);
assert.strictEqual(appsResult.rich.system.battery_max, 80);
assert.deepStrictEqual(Object.keys(appsResult.apps), ['editor.exe']);
assert.deepStrictEqual(
	plain(appsResult.rich.bursts.length_buckets),
	{ short: 3, medium: 1, long: 4 },
	'the real Apps consumer must produce a non-empty burst histogram'
);
assert.deepStrictEqual(
	plain(appsResult.apps['editor.exe'].session_durations),
	[500, 1000, 750, 2000],
	'the real Apps consumer must produce a non-empty session boxplot source'
);
assert.strictEqual(
	appsResult.apps['editor.exe'].kc_hold_sum_ms,
	1000,
	'the real Apps consumer must retain modifier hold duration'
);
assert.strictEqual(
	appsResult.apps['editor.exe'].kc_hold_count,
	5,
	'the real Apps consumer must retain modifier hold count'
);
assert.deepStrictEqual(
	plain(appsResult.rich.kc_hold['16']),
	{ s: 1000, n: 5, m: 400, tap: 3, hold: 2 },
	'the real Apps consumer must retain every canonical modifier hold field'
);

const elements = new Map();
const element = (id) => {
	if (!elements.has(id)) elements.set(id, { value: '', style: {}, innerHTML: '' });
	return elements.get(id);
};
element('date_start').value = '2025-05-01';
element('date_end').value = '2025-05-01';
const typingState = {
	manifest_dates_sorted: ['2025-05-01'],
	selected_apps: new Set(['editor.exe'])
};
const typingContext = {
	window: { metrics_manifest: manifest },
	app_state: typingState,
	document: { getElementById: element },
	get_source_mode_flags: () => ({
		show_manual: true,
		show_hs: true,
		show_llm: true,
		mpm_include_hs: true,
		mpm_include_llm: true
	}),
	format_number: (value) => String(value),
	percent_text: (value, digits = 1) => `${value.toFixed(digits)}%`,
	get_trend_svg: () => '',
	_t: (key) => key,
	INFO_SVG: '',
	render_charts: () => {},
	write_speed_card: () => {}
};
typingContext.metricsManifestLabel = compileFunction(
	read(repoPaths.rel('lab.ui', 'metrics_manifest_keys.js')),
	'metricsManifestLabel',
	typingContext
);
// Execute the real selection dependencies alongside the extracted consumer.
// Loading shared state keeps the selection constants owned by production code.
typingContext.APP_SELECTION_MODE = vm.runInNewContext(
	read(repoPaths.rel('lab.ui', 'metrics_typing/_generated/keycode_data.js')) +
		'\n' +
		read(repoPaths.rel('lab.ui', 'metrics_typing/state.js')) +
		'\nAPP_SELECTION_MODE;',
	{ window: {} }
);
typingState.app_selection_mode = typingContext.APP_SELECTION_MODE.SUBSET;
for (const name of ['has_typing_app_selection', 'matches_typing_app_selection']) {
	typingContext[name] = compileFunction(typingSource, name, typingContext);
}
const computeManifestMetrics = compileFunction(
	typingSource,
	'compute_manifest_metrics',
	typingContext
);
computeManifestMetrics();
assert.deepStrictEqual(
	plain(typingState.hourly_series['09'].e_buckets),
	{ 250: 4, 500: 2, 1000: 4 },
	'the real Typing consumer must produce non-empty hourly error buckets'
);
assert.deepStrictEqual(
	plain(typingState.minute5_series['2025-05-01T09:00'].e_buckets),
	{ 250: 3, 500: 3 },
	'the real Typing consumer must produce non-empty five-minute error buckets'
);
assert.deepStrictEqual(
	plain(typingState.time_series['2025-05-01'].daily_e_buckets),
	{ 250: 4, 500: 2, 1000: 4 },
	'the precision chart must receive the same canonical threshold buckets'
);

const selectionState = {
	selected_apps: new Set(),
	did_apply_initial_reset: true,
	app_selection_mode: 'all'
};
const selectionContext = {
	window: { metrics_manifest: manifest },
	app_state: selectionState,
	APP_SELECTION_MODE: { ALL: 'all', NONE: 'none', UNINITIALIZED: 'initial' },
	document: { getElementById: element },
	update_app_btn_text() {},
	compute_manifest_metrics() {},
	request_range_data() {},
	ensure_live_refresh() {}
};
selectionContext.metricsManifestLabel = compileFunction(
	read(repoPaths.rel('lab.ui', 'metrics_manifest_keys.js')),
	'metricsManifestLabel',
	selectionContext
);
selectionContext.update_manifest_scope = compileFunction(
	typingSource,
	'update_manifest_scope',
	selectionContext
);
const processManifest = compileFunction(typingSource, 'process_manifest', selectionContext);
processManifest();
assert.deepStrictEqual(
	plain(selectionState.available_apps),
	['editor.exe'],
	'system counters must not become selectable applications or range filters'
);
assert.deepStrictEqual(Array.from(selectionState.selected_apps), ['editor.exe']);

console.log('PASS test-metrics-manifest-contract');
