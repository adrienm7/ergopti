// tools/test/test-keystats-timings-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Pinned Timing Copies Single-Source Guard
 * DESCRIPTION:
 * Some Windows timing constants are still declared as AHK literals although the
 * shared timing registry (_shared/core/timing/data/constants.toml) holds the same
 * value: a `static` class constant or a top-level `global` that AHK v2
 * initialises before boot loads the registry. This gate pins each such copy to
 * its registry key, so the registry — the documented single source — can never
 * again describe a timing the driver does not use.
 *
 * ROOT CAUSE ENCODED:
 * The first three pairs (CONTEXT_TTL_MS, PARK_CHECK_MS, TOPO_TICK_MS) had
 * silently drifted from the shipped AHK constants (500 vs 1000, 100 vs 250, 500
 * vs 1500). Twenty more registry keys had no reader at all and nothing
 * comparing them with the constant they documented, so tuning them changed
 * nothing and a drift was invisible.
 *
 * FEATURES & RATIONALE:
 * 1. One table, PINS, lists every pinned copy. test-timings-registry-liveness.cjs
 *    reads it: a pin counts as a reader of its key, and a key with neither a
 *    runtime reader nor a pin fails there.
 * 2. Each declaration must exist exactly once in its file. A missing one means
 *    the constant was renamed or moved and the pin silently stopped guarding
 *    it; two of them make the value ambiguous.
 * 3. Second-valued copies (`*_SEC`) are converted, never re-declared in ms here.
 * 4. Page scripts (SOURCE_PINS) cannot read the registry either; their copy is pinned the same way.
 * 5. Negative mutations prove the comparison can fail.
 *
 * NOTE — duplication is still duplication:
 * These copies are not READ from the registry at runtime yet. Wiring a static
 * class constant needs the reassign-at-boot pattern (a sentinel, a loader run
 * after TimingsLoadShared) and a live Windows boot to verify load order. Until a
 * copy is wired, this pin is its single-source guarantee; once wired, its entry
 * is deleted.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const { appPath } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const REGISTRY_PATH = '_shared/core/timing/data/constants.toml';
const MS_PER_SEC = 1000;

const KEYSTATS = 'windows/metrics/engine/';

/**
 * Builds one pin. `name` is the declared AHK constant; `unit` is 'sec' when the
 * copy holds seconds (the registry always holds milliseconds).
 * @returns {{section: string, key: string, file: string, name: string, unit: string}}
 */
function pin(section, key, file, name, unit = 'ms') {
	return { section, key, file, name, unit };
}

/** Every AHK literal copy of a registry key. */
const PINS = [
	pin('keystats', 'ingest_tick_ms', KEYSTATS + 'constants.ahk', 'INGEST_TICK_MS'),
	pin('keystats', 'think_pause_ms', KEYSTATS + 'constants.ahk', 'THINK_PAUSE_MS'),
	pin('keystats', 'night_wake_end_ms', KEYSTATS + 'walker/walker_core.ahk', 'NIGHT_WAKE_END_MS'),
	pin('keystats', 'max_keystroke_delay_ms', KEYSTATS + 'constants.ahk', 'WPM_MAX_DELAY_MS'),
	pin('keystats', 'midnight_check_tick_ms', KEYSTATS + 'constants.ahk', 'MIDNIGHT_CHECK_TICK_MS'),
	pin(
		'keystats',
		'micro_idle_timeout_ms',
		KEYSTATS + 'system/watchers.ahk',
		'MICRO_IDLE_TIMEOUT_MS'
	),
	pin('keystats', 'session_timeout_ms', KEYSTATS + 'system/watchers.ahk', 'SESSION_TIMEOUT_MS'),
	pin(
		'keystats',
		'idle_check_interval_ms',
		KEYSTATS + 'system/watchers.ahk',
		'IDLE_CHECK_INTERVAL_MS'
	),
	pin('keystats', 'hook_flush_period_ms', KEYSTATS + 'capture/hook.ahk', 'FLUSH_PERIOD_MS'),
	pin('keystats', 'hook_context_ttl_ms', KEYSTATS + 'capture/hook.ahk', 'CONTEXT_TTL_MS'),
	pin('keystats', 'topo_tick_ms', KEYSTATS + 'system/window_topology.ahk', 'TOPO_TICK_MS'),
	pin('keystats', 'av_state_fast_tick_ms', KEYSTATS + 'capture/av_state.ahk', 'AVSTATE_TICK_MS'),
	pin('keystats', 'av_state_slow_tick_ms', KEYSTATS + 'capture/av_state.ahk', 'SLOW_TICK_MS'),
	pin('keystats', 'network_wifi_tick_ms', KEYSTATS + 'system/network.ahk', 'NETWORK_TICK_MS'),
	pin('keystats', 'network_reach_tick_ms', KEYSTATS + 'system/network.ahk', 'REACH_TICK_MS'),
	pin('keystats', 'network_vpn_tick_ms', KEYSTATS + 'system/network.ahk', 'VPN_TICK_MS'),
	pin('keystats', 'sensor_tick_ms', KEYSTATS + 'capture/sensors.ahk', 'SENSOR_TICK_MS'),
	pin(
		'keystats',
		'mouse_scroll_burst_gap_ms',
		KEYSTATS + 'capture/mouse.ahk',
		'SCROLL_BURST_GAP_MS'
	),
	pin('keystats', 'mouse_park_check_ms', KEYSTATS + 'capture/mouse.ahk', 'PARK_CHECK_MS'),
	pin('keystats', 'mouse_park_idle_ms', KEYSTATS + 'capture/mouse.ahk', 'PARK_IDLE_MS'),
	pin(
		'keystats',
		'roi_halflife_check_ms',
		KEYSTATS + 'privacy/trigger_roi.ahk',
		'HALFLIFE_CHECK_MS'
	),
	pin(
		'keystats',
		'paste_burst_window_ms',
		KEYSTATS + 'capture/clipboard.ahk',
		'PASTE_BURST_WINDOW_MS'
	),
	pin(
		'keystats',
		'app_category_save_debounce_ms',
		KEYSTATS + 'apps/categories.ahk',
		'DEFERRED_SAVE_RETRY_MS'
	),
	pin('ergonomics', 'block_break_ms', KEYSTATS + 'ergonomics.ahk', 'BLOCK_BREAK_MS'),
	pin('ergonomics', 'block_warn_ms', KEYSTATS + 'ergonomics.ahk', 'BLOCK_WARN_MS'),
	pin('ergonomics', 'flow_window_ms', KEYSTATS + 'ergonomics.ahk', 'FLOW_WINDOW_MS'),
	pin('ergonomics', 'hesitation_ms', KEYSTATS + 'ergonomics.ahk', 'HESITATION_MS'),
	pin(
		'ergonomics',
		'hesitation_cooldown_ms',
		KEYSTATS + 'ergonomics.ahk',
		'HESITATION_COOLDOWN_MS'
	),
	pin(
		'tooltip',
		'infinite_ttl_ms',
		'windows/ai/engine/bridge.ahk',
		'_LLM_INFINITE_TOOLTIP_SEC',
		'sec'
	),
	pin(
		'tooltip',
		'hotstring_min_ttl_ms',
		'windows/ai/engine/bridge.ahk',
		'_LLM_MIN_TOOLTIP_DURATION_SEC',
		'sec'
	),
	pin(
		'gestures',
		'gesture_auto_configure_delay_ms',
		'windows/gestures/engine/init.ahk',
		'GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS'
	),
	pin(
		'limits',
		'process_output_bytes',
		'windows/diagnostics/adapters/crash_report_worker.ahk',
		'CRASH_REPORT_WORKER_MAX_OUTPUT_BYTES'
	),
	pin(
		'limits',
		'process_output_bytes',
		'windows/core/network/adapters/http_client.ahk',
		'SYSTEM_PROXY_WORKER_MAX_OUTPUT_BYTES'
	)
];

/**
 * A page script cannot read the registry, so its copy is pinned too, and so is
 * the macOS HTTP client, which tests build without driver paths. `pattern`
 * captures the factors whose product is the value in milliseconds.
 */
const LONG_SESSION = /\bLONG_SESSION_THRESHOLD_MS\s*=\s*(\d+)\s*\*\s*(\d+)\s*\*\s*(\d+)/g;
const SOURCE_PINS = [
	{
		section: 'limits',
		key: 'process_output_bytes',
		file: '_shared/ai/engine/policy/process_limits.lua',
		pattern: /\bmax_output_bytes\s*=\s*(\d+)\b/g
	},
	{
		section: 'adapters',
		key: 'stale_temp_age_ms',
		file: 'windows/core/text/engine/toml/helpers.ahk',
		pattern: /^StaleTempAgeMs\(\) \{\n\treturn (\d+)\n\}$/gm
	},
	{
		section: 'adapters',
		key: 'default_timeout_ms',
		file: 'macos/core/network/adapters/http_client.lua',
		pattern: /^local HTTP_CLIENT_DEFAULT_TIMEOUT_MS\s*=\s*(\d+)\s*$/gm
	},
	{
		section: 'hotstrings',
		key: 'collision_report_items',
		file: '_shared/hotstrings/engine/matcher/collisions.lua',
		pattern: /^M\.DEFAULT_LIMIT = (\d+)$/gm
	},
	...[
		['_shared/core/text/engine/utils_core.lua', /^local MAX_SHIFTED_SIGNS = (\d+)$/gm],
		[
			'_shared/ui/layout_analysis/shortcut_typing/shortcut_typing.js',
			/\bconst MAX_SHIFTED_SIGNS = (\d+);/g
		],
		[
			repoPaths.abs('hotstrings_web', 'src', 'web', 'casing.ts'),
			/\bconst MAX_SHIFTED_SIGNS = (\d+);/g
		],
		[
			repoPaths.abs('ergoptia.android', 'src', 'keyboard', 'Hotstrings.java'),
			/\bint MAX_SHIFTED_SIGNS = (\d+);/g
		],
		[
			repoPaths.abs('ergoptia.ios', 'src', 'core', 'Hotstrings.swift'),
			/\blet mostShiftedSigns = (\d+)$/gm
		]
	].map(([file, pattern]) => ({
		section: 'hotstrings',
		key: 'shifted_signs_per_trigger',
		file,
		pattern
	})),
	...[
		['hotstring_editor_focus_delay_ms', /\bconst FOCUS_DELAY_MS = (\d+);/g],
		['hotstring_editor_edit_focus_delay_ms', /\bconst EDIT_FOCUS_DELAY_MS = (\d+);/g],
		['hotstring_editor_add_entry_delay_ms', /\bconst ADD_ENTRY_DELAY_MS = (\d+);/g]
	].map(([key, pattern]) => ({
		section: 'ui',
		key,
		file: '_shared/ui/hotstring_editor/script.js',
		pattern
	})),
	...[
		['token_prompt_focus_retry_first_ms', /\bconst FOCUS_RETRY_FIRST_MS = (\d+);/g],
		['token_prompt_focus_retry_second_ms', /\bconst FOCUS_RETRY_SECOND_MS = (\d+);/g]
	].map(([key, pattern]) => ({
		section: 'ui',
		key,
		file: '_shared/ui/token_prompt/script.js',
		pattern
	})),
	{
		section: 'ui',
		key: 'studio_history_steps',
		file: '_shared/ui/edit_history.js',
		pattern: /\bconst HISTORY_LIMIT = (\d+);/g
	},
	{
		section: 'ui',
		key: 'metrics_typing_dispatch_delay_ms',
		file: '_shared/ui/metrics_typing/data.js',
		pattern: /\bconst DISPATCH_DELAY_MS = (\d+);/g
	},
	{
		section: 'limits',
		key: 'menu_item_ref_bytes',
		file: '_shared/ui/workflow_model.js',
		pattern: /\bconst MENU_ITEM_MAX_BYTES = (\d+);/g
	},
	{
		section: 'limits',
		key: 'focus_window_class_bytes',
		file: 'linux/platform/focus/compositor_focus.lua',
		pattern: /^M\.MAX_CLASS_BYTES = (\d+)$/gm
	},
	...['metrics_apps/state.js', 'metrics_typing/data.js'].map((page) => ({
		section: 'keystats',
		key: 'long_session_threshold_ms',
		file: '_shared/ui/' + page,
		pattern: LONG_SESSION
	}))
];

/**
 * Compares every source pin with the registry.
 * @param {Object} registry Parsed timing registry.
 * @param {(rel: string) => string} readSource Returns a file's text.
 * @param {Object[]} pins The source pin table.
 * @returns {string[]} One message per broken pin.
 */
function sourcePinErrors(registry, readSource, pins) {
	const errors = [];
	for (const p of pins) {
		const expected = registry[p.section] && registry[p.section][p.key];
		if (typeof expected !== 'number') {
			errors.push(
				`[${p.section}].${p.key} is not in ${REGISTRY_PATH}, but ${p.file} is pinned to it.`
			);
			continue;
		}
		const found = [...readSource(p.file).matchAll(p.pattern)];
		const value = found.length === 1 ? found[0].slice(1).reduce((a, b) => a * Number(b), 1) : NaN;
		if (found.length !== 1) {
			errors.push(`${p.file}: expected exactly one ${p.key} value, found ${found.length}.`);
		} else if (value !== expected) {
			errors.push(
				`${p.file}: ${p.key} = ${value} but [${p.section}].${p.key} = ${expected}. ` +
					'Make them equal: the page cannot read the registry, so this copy follows it.'
			);
		}
	}
	return errors;
}

/**
 * Compares every pin with the registry.
 * @param {Object} registry Parsed timing registry ([section][key] = number).
 * @param {(rel: string) => string} readSource Returns a driver file's text.
 * @param {Object[]} pins The pin table.
 * @returns {string[]} One message per broken pin.
 */
function pinErrors(registry, readSource, pins) {
	const errors = [];
	for (const p of pins) {
		const expected = registry[p.section] && registry[p.section][p.key];
		if (typeof expected !== 'number') {
			errors.push(
				`[${p.section}].${p.key} is not in ${REGISTRY_PATH}, but ${p.file} ${p.name} ` +
					'is pinned to it. Fix the pin, or restore the key.'
			);
			continue;
		}
		const src = readSource(p.file);
		const decl = new RegExp(
			'^[ \\t]*(?:static|global)[ \\t]+' + p.name + '[ \\t]*:=[ \\t]*(\\d+(?:\\.\\d+)?)\\b',
			'gm'
		);
		const found = [...src.matchAll(decl)];
		if (found.length !== 1) {
			errors.push(
				`${p.file}: expected exactly one literal declaration of ${p.name}, found ` +
					`${found.length}. A renamed or moved constant leaves its pin guarding nothing.`
			);
			continue;
		}
		const raw = Number(found[0][1]);
		const asMs = p.unit === 'sec' ? raw * MS_PER_SEC : raw;
		if (Math.abs(asMs - expected) > 1e-9) {
			const line = src.slice(0, found[0].index).split('\n').length;
			errors.push(
				`${p.file}:${line}: ${p.name} = ${raw}${p.unit === 'sec' ? ' s' : ' ms'} but ` +
					`[${p.section}].${p.key} = ${expected} ms. Fix: make them equal — the AHK ` +
					'literal is what Windows ships, the registry is what every other reader and ' +
					'every maintainer trusts.'
			);
		}
	}
	return errors;
}

/** Runs the gate on the real tree, then proves it can fail. */
function main() {
	const registry = toml.parse(fs.readFileSync(appPath(REGISTRY_PATH), 'utf8'));
	const readSource = (file) =>
		fs.readFileSync(path.isAbsolute(file) ? file : appPath(file), 'utf8');
	const errors = [
		...pinErrors(registry, readSource, PINS),
		...sourcePinErrors(registry, readSource, SOURCE_PINS)
	];

	const first = PINS[0];
	const drifted = structuredClone(registry);
	drifted[first.section][first.key] += 1;
	const secPin = PINS.find((p) => p.unit === 'sec');
	const mutations = [
		['registry value drifted from its pin', drifted, readSource, first],
		['pinned constant removed from its file', registry, () => 'class Empty {\n}\n', first],
		[
			'pinned constant declared twice',
			registry,
			(rel) =>
				readSource(rel) +
				`\nclass Copy {\n    static ${first.name} := ${registry[first.section][first.key]}\n}\n`,
			first
		],
		[
			'a seconds copy holding milliseconds',
			registry,
			(rel) =>
				readSource(rel).replace(
					new RegExp('(' + secPin.name + '[ \\t]*:=[ \\t]*)\\d+(?:\\.\\d+)?'),
					(all, head) => head + String(registry[secPin.section][secPin.key])
				),
			secPin
		]
	];
	const jsPin = SOURCE_PINS[0];
	const jsDrifted = structuredClone(registry);
	jsDrifted[jsPin.section][jsPin.key] += 1;
	if (sourcePinErrors(jsDrifted, readSource, [jsPin]).length === 0)
		errors.push('negative mutation was not rejected: registry value drifted from its source pin');
	if (sourcePinErrors(registry, () => 'window.x = {};', [jsPin]).length === 0)
		errors.push('negative mutation was not rejected: pinned source value removed');
	for (const [name, reg, reader, target] of mutations) {
		if (pinErrors(reg, reader, [target]).length === 0)
			errors.push(`negative mutation was not rejected: ${name}`);
	}

	if (errors.length > 0) {
		console.error('\x1b[31m[ERROR] Pinned timing copies are not single-sourced:\x1b[0m');
		for (const e of errors) console.error('    ' + e);
		process.exit(1);
	}

	console.log(
		`\x1b[32m[OK] ${PINS.length} pinned AHK and ${SOURCE_PINS.length} pinned source timing copies match the shared timing registry.\x1b[0m`
	);
}

if (require.main === module) main();

module.exports = { PINS, SOURCE_PINS, pinErrors, sourcePinErrors };
