// tools/lib/features/tap-dance-fields.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Dance Fields
 * DESCRIPTION:
 * Derives, for the Node tools and gates, the tap-dance fields of a tap-hold key
 * from [tap_dance] of the shared file spec: the maximum number of taps is
 * written there only. The Lua drivers derive the same names in
 * tap_hold/engine/tap_dance_fields.lua and Windows in its tap-hold loader.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const toml = require('smol-toml');
const { shared } = require('../paths.cjs');

/** The shared file spec that declares [tap_dance]. */
const SPEC_FILE = shared('tap_hold/data/shared_file.toml');

/**
 * Derives the fields of a decoded [tap_dance].
 * @param {{max_tap_count: number, tap_field: string, hold_field: string}} section
 * @returns {{max: number, taps: Map<number,string>, holds: Map<number,string>}}
 *   `taps` is keyed by the number of taps, `holds` by the taps before the hold.
 */
function derive(section) {
	const max = section.max_tap_count;
	if (!Number.isInteger(max) || max < 2) throw new Error('[tap_dance] max_tap_count is unusable');
	const taps = new Map();
	const holds = new Map();
	for (let count = 2; count <= max; count++) {
		taps.set(count, section.tap_field.replace('{n}', String(count)));
		holds.set(count - 1, section.hold_field.replace('{n}', String(count - 1)));
	}
	return { max, taps, holds };
}

/**
 * The fields the repository ships.
 * @returns {ReturnType<typeof derive>}
 */
function load() {
	return derive(toml.parse(fs.readFileSync(SPEC_FILE, 'utf8')).tap_dance);
}

/**
 * The several-tap actions of a key's shipped slots, by number of taps.
 * @param {Record<string, unknown>} slots The key's fields.
 * @returns {[number, string][]}
 */
function tapActions(slots) {
	return [...load().taps]
		.map(([taps, field]) => [taps, slots[field]])
		.filter(([, action]) => typeof action === 'string' && action !== '');
}

/**
 * The same actions as label segments, after the single tap's: « Copy / ×2 Cut ».
 * @param {Record<string, unknown>} slots The key's fields.
 * @param {function(string, string): object[]} label Segments of one action.
 * @param {string} context Error context.
 * @returns {object[]}
 */
function tapSegments(slots, label, context) {
	return tapActions(slots).flatMap(([taps, action]) => [
		{ text: ` / ×${taps} ` },
		...label(action, `${context} ×${taps}`)
	]);
}

module.exports = { SPEC_FILE, load, tapActions, tapSegments };
