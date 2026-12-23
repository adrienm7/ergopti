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
 * 1. One source: every tap and hold comes from the tables the drivers read,
 *    [hs_tap_hold] on the Mac board the site draws and [tap_hold.keys.*] on the
 *    ErgoDox, so a changed default reaches the site.
 * 2. Fail fast: a default key the site does not place, or an action or a hold
 *    it cannot name, throws instead of drawing a stale or empty key.
 * 3. No Svelte or browser dependency, so a Node gate runs it on the real file.
 * ==============================================================================
 */

import { parse as parseToml } from 'smol-toml';
import { SITE_GEOMETRY } from './siteGeometry.js';

// ============================
// ======= 1/ Constants =======
// ============================

/**
 * The tap-hold keys of each drawn geometry: the table of defaults.toml its
 * computers read, and where each key of that table sits (geometry key id). The
 * site's row-staggered board is a Mac's, so it shows the macOS defaults; the
 * ErgoDox shows those of Windows and Linux. null keeps a key off a geometry
 * whose arrangement gives that position another role (the ErgoDox's copy,
 * paste and cut keys) or that draws no such key (the Mac board without Esc).
 */
const SOURCES = Object.freeze({
	[SITE_GEOMETRY]: Object.freeze({
		platform: 'macos',
		positions: Object.freeze({
			escape: null,
			tab: 'Tab',
			caps_lock: 'CapsLock',
			left_shift: 'ShiftLeft',
			fn: 'Fn',
			left_control: 'ControlLeft',
			left_option: 'AltLeft',
			left_command: 'MetaLeft',
			spacebar: 'Space',
			right_command: 'MetaRight',
			right_option: 'AltRight',
			right_shift: 'ShiftRight',
			return_or_enter: 'Enter',
			delete_or_backspace: 'Backspace'
		})
	}),
	ergodox: Object.freeze({
		platform: 'pc',
		positions: Object.freeze({
			caps_lock: null,
			left_shift: null,
			left_ctrl: 'L_T0',
			left_alt: 'L_T1',
			right_ctrl: 'R_T0',
			alt_gr: 'R_T4',
			tab: 'R_T3'
		})
	})
});

/** What the macOS table writes for a key that keeps its own tap or hold. */
const NATIVE = 'none';

/** The keyviz legend of each tap action of defaults.toml, Windows and Linux ids then macOS ones. */
const TAP_LEGENDS = Object.freeze({
	enter: 'enter',
	copy: 'copy',
	paste: 'paste',
	backspace: 'backspace',
	tab: 'tab',
	one_shot_shift: 'one_shot',
	alt_tab_monitor: 'alt_tab',
	return: 'enter',
	cut: 'cut',
	delete_fwd: 'delete',
	sticky_shift: 'one_shot'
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

/** The keyviz legend, or chord of legends, of each macOS hold action. */
const MACOS_HOLD_LEGENDS = Object.freeze({
	alt: 'option',
	altgr: 'alt_graph',
	cmd: 'command',
	cmd_shift: Object.freeze(['command', 'shift']),
	ctrl: 'control',
	layer: 'layer',
	shift: 'shift'
});

// ============================
// ======= 2/ Derivation ======
// ============================

/** The keyviz legend of one action, refusing an action the site cannot name. */
function legendOf(table, value, what, keyId) {
	if (!Object.hasOwn(table, value))
		throw new Error(`The tap-hold key ${keyId} has a ${what} ${value} the site cannot name`);
	return table[value];
}

/** The hold and tap legends of one key of the [tap_hold.keys.*] tables. */
function pcLegends(entry, keyId) {
	const legends = {};
	if (typeof entry.hold_modifier === 'string')
		legends.hold = legendOf(HOLD_MODIFIER_LEGENDS, entry.hold_modifier, 'hold', keyId);
	else if (typeof entry.hold_layer === 'string')
		legends.hold = legendOf(HOLD_LAYER_LEGENDS, entry.hold_layer, 'hold layer', keyId);
	if (typeof entry.tap_action === 'string')
		legends.tap = legendOf(TAP_LEGENDS, entry.tap_action, 'tap', keyId);
	if (Object.keys(legends).length === 0)
		throw new Error(`The tap-hold key ${keyId} has neither a tap nor a hold`);
	return legends;
}

/** The hold and tap legends of one key of [hs_tap_hold], or null when it stays the Mac's own. */
function macosLegends(entry, keyId) {
	const legends = {};
	if (entry.hold !== NATIVE) legends.hold = legendOf(MACOS_HOLD_LEGENDS, entry.hold, 'hold', keyId);
	if (entry.tap !== NATIVE) legends.tap = legendOf(TAP_LEGENDS, entry.tap, 'tap', keyId);
	return Object.keys(legends).length === 0 ? null : legends;
}

/** The table of defaults.toml each platform reads, and how one of its keys is told. */
const PLATFORMS = Object.freeze({
	pc: { table: '[tap_hold.keys.*]', read: (data) => data?.tap_hold?.keys, legends: pcLegends },
	macos: { table: '[hs_tap_hold]', read: (data) => data?.hs_tap_hold, legends: macosLegends }
});

/**
 * The keyviz key options of the plus variant's tap-hold keys on each geometry.
 * @param {string} toml - The text of defaults.toml.
 * @returns {Readonly<Object<string, Readonly<Object<string, {hold?: string|string[], tap?: string}>>>>}
 *   Geometry type → geometry key id → its hold and tap legends.
 * @throws {Error} On a key without a place, or an action or hold without a legend.
 */
export function tapHoldKeys(toml) {
	const data = parseToml(toml);
	const byGeometry = {};
	for (const [type, { platform, positions }] of Object.entries(SOURCES)) {
		const { table, read, legends: legendsOf } = PLATFORMS[platform];
		const keys = read(data);
		if (!keys || typeof keys !== 'object' || Object.keys(keys).length === 0)
			throw new Error(`defaults.toml has no ${table} table`);
		const placed = {};
		for (const [keyId, entry] of Object.entries(keys)) {
			if (!Object.hasOwn(positions, keyId))
				throw new Error(`The site does not place the tap-hold key ${keyId} on ${type}`);
			const legends = legendsOf(entry, keyId);
			if (positions[keyId] !== null && legends !== null)
				placed[positions[keyId]] = Object.freeze(legends);
		}
		byGeometry[type] = Object.freeze(placed);
	}
	return Object.freeze(byGeometry);
}
