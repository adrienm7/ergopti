// tools/test/test-mutation-metrics-controls-filters.cjs

/**
 * ==============================================================================
 * MODULE: Dashboard Period, Source and Reset Filters
 * DESCRIPTION:
 * Drives the filter controls of the real typing dashboard page at a fixed local
 * clock: the first and last day of the default and quick periods, the
 * + Hotstrings and + AI source flags, what Reset puts back, and the refresh
 * when the window comes back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
/** An instant of the local calendar, so that the test holds in every timezone. */
const local = (year, month, day, hour = 10, minute = 30) =>
	new Date(year, month - 1, day, hour, minute).getTime();

/**
 * The Windows typing page at one instant, with the recomputations counted and
 * the range requests the host receives.
 * @param {number} now - The page's clock.
 */
function open(now = local(2026, 3, 31)) {
	const page = loadMetricsTypingPage('windows');
	const { context, elements } = page;
	const run = (code) => vm.runInContext(code, context);
	context.test_now = now;
	run(`const RealDate = Date;
		globalThis.Date = class extends RealDate {
			constructor(...parts) { super(...(parts.length ? parts : [test_now])); }
			static now() { return test_now; }
		};`);
	const timers = [];
	context.setTimeout = (callback, delay) => timers.push({ callback, delay });
	context.clearTimeout = () => {};
	const calls = [];
	for (const name of ['compute_manifest_metrics', 'apply_local_filters', 'request_range_data']) {
		const original = context[name];
		context[name] = (...args) => {
			calls.push([name, ...args]);
			return original(...args);
		};
	}
	page.posts.length = 0;
	context.window.metrics_manifest = {};
	/** Runs the short timers, as the browser would before the watchdogs. */
	const sent = () => {
		for (const timer of timers.splice(0)) if (!(timer.delay >= 1000)) timer.callback();
		return page.posts.splice(0).map((post) => JSON.parse(post));
	};
	const ranges = () => sent().filter((post) => post.action === 'range');
	const field = (id) => elements.get(id);
	const dates = () => [field('date_start').value, field('date_end').value];
	const quick = (preset) => {
		field('quick_range').value = preset;
		run('apply_quick_date_range()');
	};
	return { page, context, elements, run, timers, calls, sent, ranges, field, dates, quick };
}

/** The names of the pipeline calls since the last read. */
const steps = (view) => view.calls.splice(0).map((call) => call[0]);

// =========================================
// =========================================
// ======= 1/ The default period ===========
// =========================================
// =========================================

{
	const view = open(local(2026, 3, 31));
	const range = () => plain(view.run('get_default_date_range()'));
	assert.deepEqual(range(), { start: '2026-03-31', end: '2026-03-31' }, 'nothing logged yet');
	view.context.window.metrics_manifest = { '2026-02-09': {}, '2025-12-24': {}, '2026-01-02': {} };
	assert.deepEqual(
		range(),
		{ start: '2025-12-24', end: '2026-03-31' },
		'the oldest logged day, whatever the order of the manifest'
	);
	// One logged day is enough, even before the manifest is rewritten.
	view.context.window.metrics_manifest = {};
	view.run(`app_state.manifest_dates_sorted = ['2025-11-05']`);
	assert.deepEqual(range(), { start: '2025-11-05', end: '2026-03-31' });
	view.run(`app_state.manifest_dates_sorted = ['2025-11-05', '2025-12-24']`);
	assert.deepEqual(range(), { start: '2025-11-05', end: '2026-03-31' });
	view.run('apply_default_date_range()');
	assert.deepEqual(view.dates(), ['2025-11-05', '2026-03-31']);
}
for (const missing of ['date_start', 'date_end']) {
	const view = open();
	const other = missing === 'date_start' ? 'date_end' : 'date_start';
	view.elements.delete(missing);
	view.field(other).value = 'kept';
	view.run('apply_default_date_range()');
	assert.equal(view.field(other).value, 'kept', `no ${missing}: neither field is written`);
}

// =====================================
// =====================================
// ======= 2/ The quick periods ========
// =====================================
// =====================================

for (const [now, preset, start, end] of [
	[local(2026, 3, 31), 'today', '2026-03-31', '2026-03-31'],
	// An ISO week begins on Monday: a Sunday closes it.
	[local(2026, 3, 29), 'week', '2026-03-23', '2026-03-29'],
	[local(2026, 3, 30), 'week', '2026-03-30', '2026-03-30'],
	[local(2026, 4, 1), 'week', '2026-03-30', '2026-04-01'],
	[local(2026, 3, 31), 'month', '2026-03-01', '2026-03-31'],
	[local(2026, 11, 18), 'month', '2026-11-01', '2026-11-18'],
	[local(2026, 3, 31), '30d', '2026-03-02', '2026-03-31'],
	[local(2026, 5, 31), '3m', '2026-02-28', '2026-05-31'],
	[local(2026, 5, 31), '6m', '2025-11-30', '2026-05-31'],
	[local(2026, 5, 31), 'year', '2026-01-01', '2026-05-31'],
	// A preset the page does not know reads today only, never the whole history.
	[local(2026, 5, 31), 'decade', '2026-05-31', '2026-05-31'],
	[local(2026, 5, 31), 'all', '2025-12-24', '2026-05-31'],
	[local(2026, 3, 31), 'last_hour', '2026-03-31', '2026-03-31'],
	// The two hours straddle midnight.
	[local(2026, 3, 31, 0, 30), 'last_hour', '2026-03-30', '2026-03-31']
]) {
	const view = open(now);
	view.context.window.metrics_manifest = { '2025-12-24': {} };
	view.run(`app_state.hour_window = { start_date: 'old' }`);
	view.quick(preset);
	const label = `${preset} at ${new Date(now).toString()}`;
	assert.deepEqual(view.dates(), [start, end], label);
	assert.equal(view.field('quick_range').value, '', `${label}: the list goes back to its title`);
	assert.deepEqual(steps(view), ['compute_manifest_metrics', 'request_range_data'], label);
	const asked = view.ranges();
	assert.equal(asked.length, 1, label);
	assert.deepEqual([asked[0].start_date, asked[0].end_date], [start, end], label);
	const window = plain(view.run('app_state.hour_window'));
	if (preset !== 'last_hour') assert.equal(window, null, `${label}: by day again`);
	else
		assert.deepEqual(
			window,
			{
				start_date: start,
				start_hour: start === end ? 9 : 23,
				end_date: end,
				end_hour: start === end ? 10 : 0
			},
			label
		);
}
{
	const view = open();
	view.field('date_start').value = 'kept';
	view.run(`app_state.hour_window = { start_date: 'kept' }`);
	view.run('apply_quick_date_range()');
	view.elements.delete('quick_range');
	view.run('apply_quick_date_range()');
	assert.equal(view.field('date_start').value, 'kept', 'no preset chosen changes nothing');
	assert.equal(view.run('app_state.hour_window.start_date'), 'kept');
	assert.deepEqual(steps(view), []);
}

// ======================================
// ======================================
// ======= 3/ Sources and toggles =======
// ======================================
// ======================================

/** The flags the page reads for one state of the two source buttons. */
function flags(hs, llm) {
	return {
		show_manual: true,
		show_hs: hs,
		show_llm: llm,
		hs_raw_mode: !hs,
		llm_raw_mode: !llm,
		mpm_include_hs: hs,
		mpm_include_llm: llm,
		texte_final: false
	};
}
{
	const view = open();
	const read = () => plain(view.run('get_source_mode_flags()'));
	view.field('btn_toggle_hs').classList.remove('active');
	view.field('btn_toggle_llm').classList.remove('active');
	steps(view);
	assert.deepEqual(read(), flags(false, false), 'manual keystrokes only');
	for (const [call, expected] of [
		['toggle_hs_source()', flags(true, false)],
		['toggle_llm_source()', flags(true, true)],
		['toggle_hs_source()', flags(false, true)],
		['toggle_llm_source()', flags(false, false)]
	]) {
		view.run(call);
		assert.deepEqual(read(), expected, call);
		assert.deepEqual(steps(view), ['compute_manifest_metrics', 'apply_local_filters'], call);
	}
	const sensitive = view.field('btn_case_sensitive');
	const before = sensitive.classList.contains('active');
	view.run(`toggle_filter('btn_case_sensitive')`);
	assert.equal(sensitive.classList.contains('active'), !before);
	assert.deepEqual(steps(view), ['compute_manifest_metrics', 'apply_local_filters']);
}
{
	const view = open();
	view.elements.delete('btn_toggle_hs');
	view.elements.delete('btn_toggle_llm');
	assert.deepEqual(plain(view.run('get_source_mode_flags()')), flags(false, false));
	for (const call of ['toggle_hs_source()', 'toggle_llm_source()']) {
		steps(view);
		view.run(call);
		assert.deepEqual(steps(view), ['compute_manifest_metrics', 'apply_local_filters'], call);
	}
}

// ===============================
// ===============================
// ======= 4/ Reset ==============
// ===============================
// ===============================

/** A page where the user has changed every filter. */
function dirtied() {
	const view = open(local(2026, 3, 31));
	view.context.window.metrics_manifest = { '2025-12-24': {} };
	for (const id of ['btn_toggle_hs', 'btn_toggle_llm', 'btn_case_sensitive'])
		view.field(id).classList.remove('active');
	view.field('date_start').value = '2026-03-30';
	view.field('date_end').value = '2026-03-30';
	view.field('pause_threshold').value = '1000';
	view.field('quick_range').value = 'week';
	view.run(`app_state.hour_window = { start_date: '2026-03-30' };
		app_state.current_tab = 'bg';
		app_state.available_apps = ['Editor', 'Browser'];
		app_state.selected_apps = new Set(['Gone']);
		app_state.app_selection_mode = APP_SELECTION_MODE.SUBSET;`);
	steps(view);
	return view;
}
/** Every filter is back to what the dashboard opens with. */
function assertReset(view) {
	assert.deepEqual(view.dates(), ['2025-12-24', '2026-03-31']);
	for (const id of ['btn_toggle_hs', 'btn_toggle_llm', 'btn_case_sensitive'])
		assert.equal(view.field(id).classList.contains('active'), true, id);
	assert.equal(view.run('app_state.hour_window'), null);
	assert.deepEqual(plain(view.run('[...app_state.selected_apps]')), ['Editor', 'Browser']);
	assert.equal(view.run('app_state.app_selection_mode'), 'all');
	assert.equal(
		view.field('app_filter_btn').innerText,
		view.context._i18n_strings['ui_typing.apps_all']
	);
	assert.equal(view.run('app_state.current_tab'), 'bg', 'the tab is the one the user reads');
}
{
	const view = dirtied();
	view.run('reset_filters()');
	assertReset(view);
	assert.equal(view.field('pause_threshold').value, '5000');
	assert.equal(view.field('quick_range').value, '');
	assert.ok(steps(view).includes('request_range_data'));
	const clears = view.sent().filter((post) => post.action === 'clear_cache');
	assert.equal(clears.length, 1, 'the user Reset recomputes from the store');
}
{
	const view = dirtied();
	view.run('reset_filters(false)');
	assertReset(view);
	const posts = view.sent();
	assert.deepEqual(
		posts.map((post) => post.action),
		['range'],
		'the first opening keeps the cache'
	);
}
{
	// A page without the two lists, or without the source buttons, still resets.
	const view = dirtied();
	for (const id of ['pause_threshold', 'quick_range', 'btn_toggle_hs', 'btn_toggle_llm'])
		view.elements.delete(id);
	view.run('reset_filters(false)');
	assert.deepEqual(view.dates(), ['2025-12-24', '2026-03-31']);
	assert.equal(view.ranges().length, 1);
}

// ============================================
// ============================================
// ======= 5/ Coming back to the window =======
// ============================================
// ============================================

{
	const view = open();
	const bound = view.page.listeners.length;
	view.run('ensure_live_refresh()');
	view.run('ensure_live_refresh()');
	const added = view.page.listeners.slice(bound);
	assert.deepEqual(
		added.map((listener) => listener.name),
		['visibilitychange', 'focus'],
		'bound once'
	);
	const [visibility, focus] = added.map((listener) => listener.callback);
	const refreshes = () => view.calls.splice(0).filter((call) => call[0] === 'request_range_data');
	view.context.document.hidden = true;
	visibility();
	assert.deepEqual(refreshes(), [], 'a hidden window asks for nothing');
	view.context.document.hidden = false;
	view.run('app_state.loading_data = true');
	visibility();
	focus();
	assert.deepEqual(refreshes(), [], 'a read is already under way');
	view.run('app_state.loading_data = false');
	visibility();
	assert.deepEqual(refreshes(), [['request_range_data', false]], 'without the loader');
	view.run('app_state.loading_data = false');
	focus();
	assert.deepEqual(refreshes(), [['request_range_data', false]]);
}

console.log('test-mutation-metrics-controls-filters: all checks passed.');
