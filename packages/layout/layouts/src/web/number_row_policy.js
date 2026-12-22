// packages/layout/layouts/src/web/number_row_policy.js

/**
 * ==============================================================================
 * MODULE: Number Row Policy (web)
 * DESCRIPTION:
 * Which ordering of the number row (native, digits first, symbols first) can
 * apply to a layout, and whether its three edge keys can join it. The browser
 * twin of the pure part of _shared/layouts/engine/layout/number_row_policy.lua
 * (mode, availability, effective, edges_availability); the menu rows and the
 * driver readiness checks of that file have no browser counterpart.
 *
 * FEATURES & RATIONALE:
 * 1. Same descriptors as the Lua owner ({Kind, Text, Action, State}), so the
 *    emulation hands both the same values and the corpus replays on both.
 * 2. Refusal reasons are stable ids, never text: the page translates them.
 * ==============================================================================
 */

// ============================
// ======= 1/ Constants =======
// ============================

/** The stored orderings of layout.direct_access_digits. */
export const NUMBER_ROW_MODES = Object.freeze(['native', 'digits', 'symbols']);

// A level class pair (plain then Shift: d own digit, s other, n nothing) -> reasons.
const AVAILABILITY = Object.freeze({
	sd: { digits: '', symbols: 'already_symbols_first' },
	ds: { digits: 'already_digits_first', symbols: '' },
	dd: { digits: 'digits_on_both', symbols: 'digits_on_both' },
	ss: { digits: 'symbols_on_both', symbols: 'symbols_on_both' },
	dn: { digits: 'incomplete', symbols: 'incomplete' },
	nd: { digits: 'incomplete', symbols: 'incomplete' }
});

// ============================
// ======= 2/ Policy ==========
// ============================

/**
 * A stored ordering, or null when the value is none.
 * @param {unknown} value
 * @returns {string|null}
 */
export function numberRowMode(value) {
	return NUMBER_ROW_MODES.includes(/** @type {string} */ (value))
		? /** @type {string} */ (value)
		: null;
}

function descriptor(value) {
	return (
		!!value &&
		typeof value === 'object' &&
		((value.Kind === 'text' && typeof value.Text === 'string' && value.Text !== '') ||
			(value.Kind === 'dead' &&
				typeof value.Action === 'string' &&
				value.Action !== '' &&
				typeof value.State === 'string' &&
				value.State !== '' &&
				typeof value.Text === 'string' &&
				value.Text !== ''))
	);
}

function levelClass(digit, value) {
	if (!descriptor(value)) return 'n';
	return value.Kind === 'text' && value.Text === digit ? 'd' : 's';
}

/**
 * Which orderings can make the row's base level differ from Shift.
 * @param {{plain: object, shift: object}[]} levels - The ten digit keys, 1 to 0.
 * @returns {{digits: string, symbols: string}} '' when usable, else the refusal id.
 */
export function numberRowAvailability(levels) {
	if (!Array.isArray(levels) || levels.length !== 10)
		throw new Error('The number-row availability needs the ten digit keys.');
	let first = null;
	let mixed = false;
	levels.forEach((key, index) => {
		const digit = String((index + 1) % 10);
		const cls = levelClass(digit, key && key.plain) + levelClass(digit, key && key.shift);
		if (first === null) first = cls;
		else if (cls !== first) mixed = true;
	});
	if (mixed) return { digits: 'mixed', symbols: 'mixed' };
	const found = AVAILABILITY[first];
	if (found) return { digits: found.digits, symbols: found.symbols };
	return { digits: 'no_digits', symbols: 'no_digits' };
}

/**
 * The ordering that applies: the stored one, or native while it cannot apply.
 * @param {unknown} mode
 * @param {{digits: string, symbols: string}} availability
 * @returns {{mode: string, reason: string}}
 */
export function effectiveNumberRow(mode, availability) {
	const stored = numberRowMode(mode);
	if (stored === null || stored === 'native') return { mode: 'native', reason: '' };
	const reason = availability[stored];
	if (reason === '') return { mode: stored, reason: '' };
	return { mode: 'native', reason };
}

/**
 * Whether the three edge keys can join the ordering in effect.
 * @param {{plain: object, shift: object}[]} edges - Backquote, Minus, Equal.
 * @param {unknown} ordering
 * @returns {string} '' when they can, else no_ordering, edges_incomplete or edges_same.
 */
export function edgesAvailability(edges, ordering) {
	if (!Array.isArray(edges) || edges.length !== 3)
		throw new Error('The edge-key availability needs the three edge keys.');
	const mode = numberRowMode(ordering);
	if (mode === null || mode === 'native') return 'no_ordering';
	for (const key of edges) {
		const plain = key && key.plain;
		const shift = key && key.shift;
		if (!descriptor(plain) || !descriptor(shift)) return 'edges_incomplete';
		if (plain.Kind === shift.Kind && plain.Text === shift.Text) return 'edges_same';
	}
	return '';
}
