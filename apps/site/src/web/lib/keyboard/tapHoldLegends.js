// apps/site/src/web/lib/keyboard/tapHoldLegends.js

/**
 * ==============================================================================
 * MODULE: Site Tap-Hold Legends
 * DESCRIPTION:
 * The tap-hold keys the site's plus variant shows, read from the drivers'
 * defaults (_shared/tap_hold/data/defaults.toml) instead of a hand-kept list
 * that drifted from them. The site owns only where each physical key sits on
 * the geometries it draws and which keyviz legend names each action.
 *
 * FEATURES & RATIONALE:
 * 1. One source: every tap and hold comes from the [tap_hold.keys.*] tables
 *    the Windows and Linux drivers read, so a changed default reaches the site.
 * 2. Fail fast: a default key the site does not place, or an action or a hold
 *    it cannot name, throws instead of drawing a stale or empty key.
 * 3. No Svelte or browser dependency, so a Node gate runs it on the real file.
 * ==============================================================================
 */

import { parse as parseToml } from 'smol-toml';

// ============================
// ======= 1/ Constants =======
// ============================

/**
 * Where each tap-hold key of defaults.toml sits on a drawn geometry (geometry
 * key id), by catalogue id; null keeps a key off a geometry whose arrangement
 * gives that position another role (the ErgoDox's copy, paste and cut keys).
 */
const POSITIONS = Object.freeze({
	iso: Object.freeze({
		caps_lock: 'CapsLock',
		left_shift: 'ShiftLeft',
		left_ctrl: 'ControlLeft',
		left_alt: 'AltLeft',
		right_ctrl: 'ControlRight',
		alt_gr: 'AltRight',
		tab: 'Tab'
	}),
	ergodox: Object.freeze({
		caps_lock: null,
		left_shift: null,
		left_ctrl: 'L_T0',
		left_alt: 'L_T1',
		right_ctrl: 'R_T0',
		alt_gr: 'R_T4',
		tab: 'R_T3'
	})
});

/** The keyviz legend of each tap action of defaults.toml. */
const TAP_LEGENDS = Object.freeze({
	enter: 'enter',
	copy: 'copy',
	paste: 'paste',
	backspace: 'backspace',
	tab: 'tab',
	one_shot_shift: 'one_shot',
	alt_tab_monitor: 'alt_tab'
});

/** The keyviz legend of each hold modifier ([tap_hold.hold_picker] modifiers). */
const HOLD_MODIFIER_LEGENDS = Object.freeze({
	ctrl: 'control',
	shift: 'shift',
	alt: 'alt',
	alt_gr: 'alt_graph',
	win: 'meta'
});

/** The keyviz legend of each hold layer ([tap_hold.hold_picker] layers). */
const HOLD_LAYER_LEGENDS = Object.freeze({ nav: 'layer' });

// ============================
// ======= 2/ Derivation ======
// ============================

/** The keyviz legend of one action, refusing an action the site cannot name. */
function legendOf(table, value, what, keyId) {
	if (!Object.hasOwn(table, value))
		throw new Error(`The tap-hold key ${keyId} has a ${what} ${value} the site cannot name`);
	return table[value];
}

/**
 * The keyviz key options of the plus variant's tap-hold keys on each geometry.
 * @param {string} toml - The text of defaults.toml.
 * @returns {Readonly<Object<string, Readonly<Object<string, {hold?: string, tap?: string}>>>>}
 *   Geometry type → geometry key id → its hold and tap legends.
 * @throws {Error} On a key without a place, or an action or hold without a legend.
 */
export function tapHoldKeys(toml) {
	const keys = parseToml(toml)?.tap_hold?.keys;
	if (!keys || typeof keys !== 'object' || Object.keys(keys).length === 0)
		throw new Error('defaults.toml has no [tap_hold.keys.*] table');
	const byGeometry = {};
	for (const [type, positions] of Object.entries(POSITIONS)) {
		const placed = {};
		for (const [keyId, entry] of Object.entries(keys)) {
			if (!Object.hasOwn(positions, keyId))
				throw new Error(`The site does not place the tap-hold key ${keyId} on ${type}`);
			const position = positions[keyId];
			if (position === null) continue;
			const legends = {};
			if (typeof entry.hold_modifier === 'string')
				legends.hold = legendOf(HOLD_MODIFIER_LEGENDS, entry.hold_modifier, 'hold', keyId);
			else if (typeof entry.hold_layer === 'string')
				legends.hold = legendOf(HOLD_LAYER_LEGENDS, entry.hold_layer, 'hold layer', keyId);
			if (typeof entry.tap_action === 'string')
				legends.tap = legendOf(TAP_LEGENDS, entry.tap_action, 'tap', keyId);
			if (Object.keys(legends).length === 0)
				throw new Error(`The tap-hold key ${keyId} has neither a tap nor a hold`);
			placed[position] = Object.freeze(legends);
		}
		byGeometry[type] = Object.freeze(placed);
	}
	return Object.freeze(byGeometry);
}
