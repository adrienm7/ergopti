// tools/test/support/metrics-figures-cards.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Figures Fixture
 * DESCRIPTION:
 * Loads the real screen-time page with every figure element it writes, and
 * builds the projection the figures are read from, empty unless stated.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./metrics-apps-page.cjs');

/** The page's text with its no-break spaces read as plain ones. */
const plain = (text) => String(text).replace(/[\u00A0\u202F]/g, ' ');

/**
 * The page, with an element for every figure id of its own markup.
 * @param {function(string, object): void} [afterScript] Observer of each script.
 * @returns {object} The page and its readers.
 */
function loadFigures(afterScript) {
	const page = loadMetricsAppsPage('macos', afterScript);
	const listeners = new Map();
	for (const [, id] of page.html.matchAll(/\bid="(kpi-[a-z0-9-]+)"/g)) {
		const node = page.context.document.createElement('p');
		node.addEventListener = (name, callback) => {
			if (!listeners.has(id)) listeners.set(id, []);
			listeners.get(id).push({ name, callback });
		};
		page.elements.set(id, node);
	}
	const run = (code) => vm.runInContext(code, page.context);
	return {
		...page,
		run,
		listeners,
		node: (id) => page.elements.get(id),
		text: (id) => plain(page.elements.get(id).textContent),
		words: (key) => plain(page.context._t(key))
	};
}

/**
 * A projection with nothing measured; each part given replaces its default.
 * @param {object} [parts] apps, _sys, and any field of `rich`.
 */
function projection(parts = {}) {
	const { apps = {}, _sys = { wifi: {}, unlock: 0 }, time, typing, system, ...rich } = parts;
	return {
		apps,
		_sys,
		rich: {
			time: {
				focus_ms: 0,
				active_ms: 0,
				passive_locked_ms: 0,
				passive_sleep_ms: 0,
				passive_count: 0,
				awake_ms: 0,
				...time
			},
			typing: { chars: 0, auto_repeat_count: 0, ...typing },
			system: {
				night_wake_count: 0,
				battery_count: 0,
				battery_sum: 0,
				battery_min: null,
				battery_max: null,
				audio_muted_ms: 0,
				wifi_changes: 0,
				space_switches: 0,
				...system
			},
			by_date: {},
			by_hour: {},
			weekday_category: {},
			sessions: { count: 0, total_active_ms: 0, longest_ms: 0, longest_app: '' },
			long_sessions: 0,
			layouts: {},
			focus_latency: { count: 0, sum_ms: 0 },
			...rich
		}
	};
}

module.exports = { loadFigures, projection, plain };
