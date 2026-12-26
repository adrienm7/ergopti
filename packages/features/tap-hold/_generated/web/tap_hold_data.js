// packages/features/tap-hold/_generated/web/tap_hold_data.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Sources:
// - apps/ergoptia/src/_shared/tap_hold/data/defaults.toml
// - apps/ergoptia/src/_shared/core/timing/data/constants.toml
// - apps/ergoptia/src/_shared/settings/data/value_schema/value_schema.json
// - apps/ergoptia/src/_shared/settings/data/features/manifest.toml
// - apps/ergoptia/src/_shared/tap_hold/data/one_shot_shift.json
// - apps/ergoptia/src/_shared/layouts/data/keycodes/physical_keys.json
// - apps/ergoptia/src/linux/tap_hold/engine/engine.lua
// Run: node tools/build/site/gen-tap-hold-web-data.cjs
// ==========================================

// The shared tap-hold data the drivers read, projected for the browser engine.
/**
 * @typedef {object} TapHoldData
 * @property {{id: string, hand: string, code: string}[]} catalog
 * @property {Record<string, {role: string, code: string}>} modifier_keys
 * @property {string[]} rollover_keys
 * @property {{modifiers: string[], layers: string[]}} hold_picker
 * @property {Record<string, import('../../src/web/engine.js').Binding>} preset
 * @property {{tap_min_ms: number, default_activation_ms: number, max_activation_ms: number,
 *   one_shot_timeout_ms: number}} timings
 * @property {{default: number, preset_values: number[], min: number, max: number}} lone_modifier_tap_max_ms
 * @property {{min: number, max: number}} one_shot_timeout_bounds
 * @property {{results: Record<string, string>, magic_key_result: string}} one_shot_shift
 */

/** @type {TapHoldData} */
export const TAP_HOLD_DATA = deepFreeze({
	"catalog": [
		{
			"id": "escape",
			"hand": "left",
			"code": "Escape"
		},
		{
			"id": "tab",
			"hand": "left",
			"code": "Tab"
		},
		{
			"id": "caps_lock",
			"hand": "left",
			"code": "CapsLock"
		},
		{
			"id": "left_shift",
			"hand": "left",
			"code": "ShiftLeft"
		},
		{
			"id": "left_ctrl",
			"hand": "left",
			"code": "ControlLeft"
		},
		{
			"id": "win",
			"hand": "left",
			"code": "MetaLeft"
		},
		{
			"id": "left_alt",
			"hand": "left",
			"code": "AltLeft"
		},
		{
			"id": "space",
			"hand": "left",
			"code": "Space"
		},
		{
			"id": "alt_gr",
			"hand": "right",
			"code": "AltRight"
		},
		{
			"id": "right_ctrl",
			"hand": "right",
			"code": "ControlRight"
		},
		{
			"id": "context_menu",
			"hand": "right",
			"code": "ContextMenu"
		},
		{
			"id": "right_shift",
			"hand": "right",
			"code": "ShiftRight"
		},
		{
			"id": "enter",
			"hand": "right",
			"code": "Enter"
		},
		{
			"id": "backspace",
			"hand": "right",
			"code": "Backspace"
		},
		{
			"id": "delete",
			"hand": "right",
			"code": "Delete"
		}
	],
	"modifier_keys": {
		"left_ctrl": {
			"role": "ctrl",
			"code": "ControlLeft"
		},
		"right_ctrl": {
			"role": "ctrl",
			"code": "ControlRight"
		},
		"left_shift": {
			"role": "shift",
			"code": "ShiftLeft"
		},
		"right_shift": {
			"role": "shift",
			"code": "ShiftRight"
		},
		"left_alt": {
			"role": "alt",
			"code": "AltLeft"
		},
		"alt_gr": {
			"role": "alt_gr",
			"code": "AltRight"
		},
		"win": {
			"role": "win",
			"code": "MetaLeft"
		},
		"MetaRight": {
			"role": "win",
			"code": "MetaRight"
		}
	},
	"rollover_keys": [
		"escape",
		"tab",
		"enter",
		"space",
		"backspace",
		"delete"
	],
	"hold_picker": {
		"modifiers": [
			"ctrl",
			"shift",
			"alt",
			"alt_gr",
			"win"
		],
		"layers": [
			"nav"
		]
	},
	"preset": {
		"caps_lock": {
			"threshold_ms": 200,
			"tap": "enter",
			"hold": "ctrl"
		},
		"left_shift": {
			"threshold_ms": 200,
			"tap": "copy",
			"hold": "shift"
		},
		"left_ctrl": {
			"threshold_ms": 200,
			"tap": "paste",
			"hold": "ctrl"
		},
		"left_alt": {
			"threshold_ms": 200,
			"tap": "backspace",
			"hold_layer": "nav"
		},
		"right_ctrl": {
			"threshold_ms": 200,
			"tap": "one_shot_shift",
			"hold": "shift"
		},
		"alt_gr": {
			"threshold_ms": 200,
			"tap": "tab",
			"hold": "alt_gr"
		},
		"tab": {
			"threshold_ms": 200,
			"tap": "alt_tab_monitor",
			"hold": "alt"
		}
	},
	"timings": {
		"tap_min_ms": 50,
		"default_activation_ms": 200,
		"max_activation_ms": 10000,
		"one_shot_timeout_ms": 2000
	},
	"lone_modifier_tap_max_ms": {
		"default": 500,
		"preset_values": [
			0,
			500,
			750,
			1000,
			1500
		],
		"min": 0,
		"max": 10000
	},
	"one_shot_timeout_bounds": {
		"min": 0,
		"max": 2147483647
	},
	"one_shot_shift": {
		"results": {
			"=": "º",
			"%": " %",
			"$": " €",
			".": " :",
			",": " ;",
			"'": " ?",
			" ": "-"
		},
		"magic_key_result": "J"
	}
});

/**
 * Freezes a JSON value and everything in it.
 * @template T
 * @param {T} value The value.
 * @returns {T} The same value, frozen.
 */
function deepFreeze(value) {
	if (value && typeof value === 'object') {
		for (const item of Object.values(value)) deepFreeze(item);
		Object.freeze(value);
	}
	return value;
}
