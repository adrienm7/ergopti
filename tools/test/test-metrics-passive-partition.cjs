// tools/test/test-metrics-passive-partition.cjs

/**
 * ==============================================================================
 * MODULE: Passive Time Is Never Subtracted From Application Time
 * DESCRIPTION:
 * Both metrics windows divided the typing time by « application time minus lock
 * and sleep ». The drivers already close the application interval at a lock or a
 * sleep, so the same hours were removed twice: shares above 100 % (491,7 % on
 * the demo data), and switches per minute of several units. This runs the real
 * renderers on a day with more passive time than half of its application time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');

const { loadMetricsAppsPage, loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const HOUR_MS = 3600 * 1000;
const DAY = '2026-01-05';
const MANIFEST = {
	[DAY]: {
		Editor: { app_time_ms: 2 * HOUR_MS, time: HOUR_MS, chars: 1000, switches_to: { Mail: 60 } },
		_system: { locked_ms: HOUR_MS, sleep_ms: 1.5 * HOUR_MS }
	}
};

/**
 * Makes every element the renderer asks for exist, and returns their texts.
 * @param {object} page - A loaded page fixture.
 * @returns {function(string): string} Reads one element's last text.
 */
function collectTexts(page) {
	const own = page.context.document.getElementById;
	const made = new Map();
	page.context.document.getElementById = (id) => {
		if (/chart|canvas/.test(id)) return null;
		const found = own(id);
		if (found) return found;
		if (!made.has(id)) made.set(id, page.context.document.createElement('span'));
		return made.get(id);
	};
	return (id) => {
		const node = page.context.document.getElementById(id);
		return String(node.textContent || node.innerHTML);
	};
}

function appsWindow() {
	const page = loadMetricsAppsPage();
	const text = collectTexts(page);
	page.context.__manifest = MANIFEST;
	vm.runInContext(
		"manifestData = __manifest; currentPeriod = 'all'; updateCharts = () => {}; renderDashboard();",
		page.context
	);
	assert.match(
		text('kpi-active-ratio'),
		/^50[.,]0/,
		'one hour typed in two hours in front is 50 %'
	);
	assert.match(text('kpi-hopping-rate'), /^0[.,]5$/, '60 switches in 120 minutes');
	assert.notEqual(text('kpi-passive-time'), '—', 'the passive time itself stays shown');
}

function typingWindow() {
	const page = loadMetricsTypingPage();
	const text = collectTexts(page);
	page.context.metrics_manifest = MANIFEST;
	vm.runInContext(
		"app_state.data = { kc: {} }; app_state.manifest_dates_sorted = ['" +
			DAY +
			"']; matches_typing_app_selection = () => true; render_wellness_kpi();",
		page.context
	);
	assert.match(text('wellness_active_ratio'), /^50[.,]0/);
	assert.match(text('wellness_passive_ms'), /^2\sh\s30$/);
}

appsWindow();
typingWindow();
console.log('metrics passive partition: both windows divide by the application time alone.');
