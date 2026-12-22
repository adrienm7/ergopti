// packages/layout/layouts/src/web/keylayout_emulation.js

/**
 * ==============================================================================
 * MODULE: Keylayout Emulation (web)
 * DESCRIPTION:
 * Types a .keylayout in the browser: given each physical key press, named by
 * its KeyboardEvent.code, with the modifiers held, it answers what Ergoptia
 * does with it (leave it to the OS, type a text in its place, or send a
 * shortcut chord's character). The browser twin of
 * _shared/layouts/engine/composer/keylayout_emulation.lua (macOS, Linux) and
 * of the Windows AutoHotkey emulation; the three and this module replay the
 * same keystroke corpus (_shared/tests/corpus/layouts/keylayout_vectors.json
 * and emulation_vectors.json), so a physical key types the same thing on every
 * OS and on the site.
 *
 * FEATURES & RATIONALE:
 * 1. One source per layout: the canonical form (schema 1) of the .keylayout,
 *    which @ergopti/keyviz's readKeylayout and the Lua reader both produce.
 *    Levels come from the layout's own modifierMap, dead keys and chained dead
 *    keys from its actions, as macOS types them.
 * 2. Same decisions as the drivers: base/Shift and AltGr layers behind their
 *    own switch, the four row switches, the number-row ordering and its edge
 *    keys, a pending dead key completed by a key left to the OS, the dead-key
 *    reset keys, the native Space chords. Names follow the Lua module, in
 *    camelCase, so a change on one side is easy to find on the other.
 * 3. Pure: no DOM, no clock, no fetch. The caller hands it the canonical form
 *    and the shared tables (the generated web data of this package).
 * 4. Fail fast: an unknown convention, a broken action or chain raises at
 *    compile time (keylayout_model.js), never on a key.
 * ==============================================================================
 */

import {
	NEUTRAL,
	comboKey,
	compile,
	keyMapIndex,
	macCodes,
	printable,
	resolve,
	step
} from './keylayout_model.js';
import {
	edgesAvailability,
	effectiveNumberRow,
	numberRowAvailability
} from './number_row_policy.js';
import { ROW_IDS, emulatesRow, rowKeys } from './rows_policy.js';

// The steps of the model a caller of the emulation needs beside the session's.
export { NEUTRAL, comboKey, compile, keyMapIndex, macCodes, printable, resolve, step };

// ============================
// ======= 1/ Constants =======
// ============================

/** What a press decides. */
export const PASS = 'pass'; // the OS types the key itself
export const TYPE = 'type'; // the press is consumed and the text (maybe '') typed
export const TYPE_PASS = 'type_pass'; // the text is typed, then the key itself reaches the OS
export const SHORTCUT = 'shortcut'; // the chord keeps its modifiers on the key typing the text

// Keys that end a pending dead key without typing through the layout.
const DEAD_RESET_KEYS = Object.freeze(
	new Set([
		'Backspace',
		'Escape',
		'Enter',
		'Tab',
		'Delete',
		'ArrowLeft',
		'ArrowRight',
		'ArrowUp',
		'ArrowDown',
		'Home',
		'End',
		'PageUp',
		'PageDown'
	])
);

// The space bar's chords stay native: Cmd/Win/Ctrl+Space are system shortcuts.
const NATIVE_CHORD_KEYS = Object.freeze(new Set(['Space']));

/** The ten digit keys, 1 to 0, and the three edge keys of the number row. */
export const DIGIT_KEYS = Object.freeze([
	'Digit1',
	'Digit2',
	'Digit3',
	'Digit4',
	'Digit5',
	'Digit6',
	'Digit7',
	'Digit8',
	'Digit9',
	'Digit0'
]);
export const EDGE_KEYS = Object.freeze(['Backquote', 'Minus', 'Equal']);

const own = (object, key) => Object.prototype.hasOwnProperty.call(object, key);

// ============================
// ======= 2/ Chords ==========
// ============================

// The first code point of a text.
function firstCodePoint(text) {
	const point = text.codePointAt(0);
	return point === undefined ? '' : String.fromCodePoint(point);
}

/**
 * The character a shortcut chord sends for a physical key.
 * @param {object} model
 * @param {string} code - KeyboardEvent.code.
 * @param {'ctrl'|'alt'|'win'} modifier
 * @returns {string} One character, or '' when the layout types none or a dead key there.
 */
function shortcutChar(model, code, modifier) {
	const mac = model.macCodes.get(code);
	const index = model.levels[modifier];
	if (mac === undefined || index === undefined) return '';
	const resolved = resolve(model, index, mac);
	if (resolved.kind !== 'text') return '';
	return firstCodePoint(resolved.text) === resolved.text ? resolved.text : '';
}

// ============================
// ======= 3/ Session =========
// ============================

/**
 * The row of every physical key of the four emulated rows.
 * @param {{keys: Record<string, object>}} registry - The physical-key registry.
 * @returns {Map<string, string>} KeyboardEvent.code -> row id.
 */
export function rowMap(registry) {
	const rows = new Map();
	for (const [row, codes] of Object.entries(rowKeys(registry)))
		for (const code of codes) rows.set(code, row);
	return rows;
}

// The policy descriptor of what a key types on one level.
function descriptor(model, index, mac) {
	const resolved = resolve(model, index, mac);
	if (resolved.kind === 'text') return { Kind: 'text', Text: resolved.text };
	if (resolved.kind === 'dead')
		return { Kind: 'dead', Action: resolved.action, State: resolved.state, Text: resolved.text };
	return { Kind: 'none', Text: '' };
}

/**
 * Which keys exchange their base and Shift levels under the number-row options.
 * @param {object} model
 * @param {string} mode - layout.direct_access_digits.
 * @param {boolean} edges - layout.number_row_reorder_edges.
 * @param {boolean} caps
 * @returns {{swaps: Set<string>, effective: {mode: string, reason: string}}}
 */
export function numberRowSwaps(model, mode, edges, caps) {
	const plain = model.levels[comboKey(false, caps, false)];
	const shifted = model.levels[comboKey(true, caps, false)];
	const levels = (codes) =>
		codes.map((code) => {
			const mac = model.macCodes.get(code);
			return { plain: descriptor(model, plain, mac), shift: descriptor(model, shifted, mac) };
		});
	const effective = effectiveNumberRow(mode, numberRowAvailability(levels(DIGIT_KEYS)));
	const swaps = new Set();
	if (effective.mode === 'native') return { swaps, effective };
	for (const code of DIGIT_KEYS) swaps.add(code);
	if (edges === true && edgesAvailability(levels(EDGE_KEYS), effective.mode) === '')
		for (const code of EDGE_KEYS) swaps.add(code);
	return { swaps, effective };
}

/**
 * Starts typing a compiled layout.
 * @param {object} model - compile's model.
 * @param {Map<string, string>} rows - rowMap's map.
 * @returns {object} The session.
 */
export function newSession(model, rows) {
	if (!model || typeof model.levels !== 'object')
		throw new Error('A session needs a compiled layout.');
	if (!(rows instanceof Map)) throw new Error('A session needs the physical row map.');
	return { model, rows, state: NEUTRAL, config: null };
}

/** Whether a choice of an accented shortcut is resolved: its letter, or none picked. */
function isResolvedChoice(choice) {
	if (!choice || typeof choice !== 'object') return false;
	const { letter } = choice;
	return letter === undefined || letter === null || typeof letter === 'string';
}

/**
 * The chord character of each accented letter: the letter the user picked, else
 * the layout's own letter for it.
 * @param {Record<string, {letter?: string|null}>} choices - id -> resolved choice.
 * @param {Record<string, string>} letters - id -> the accented letter (è, ê, é, à, ★).
 * @param {Record<string, string>} [layoutLetters] - id -> the letter the layout defines.
 * @returns {Record<string, string>} accented letter -> chord letter.
 */
export function accentedChoices(choices, letters, layoutLetters) {
	if (!choices || typeof choices !== 'object' || !letters || typeof letters !== 'object')
		throw new Error('The accented shortcuts need the choices and their letters.');
	if (layoutLetters !== undefined && (layoutLetters === null || typeof layoutLetters !== 'object'))
		throw new Error("The layout's accented shortcut letters are a table.");
	const accented = {};
	for (const [id, letter] of Object.entries(letters)) {
		const choice = choices[id];
		if (!isResolvedChoice(choice))
			throw new Error(`The accented shortcut ${id} has no resolved choice.`);
		const picked = choice.letter ?? (layoutLetters ? layoutLetters[id] : undefined);
		if (picked !== undefined && picked !== null) accented[letter] = picked;
	}
	return accented;
}

/**
 * Applies the [layout] settings the session decides with.
 * @param {object} session
 * @param {{base: boolean, alt_gr: boolean, layout: Record<string, boolean>,
 *   number_row?: string, edges?: boolean, accented?: Record<string, string>}} settings
 * @returns {{false: {mode: string, reason: string}, true: {mode: string, reason: string}}}
 *   The number-row ordering in effect without and with CapsLock.
 */
export function configure(session, settings) {
	if (!settings || typeof settings.base !== 'boolean' || typeof settings.alt_gr !== 'boolean')
		throw new Error('The emulation settings need the base and AltGr switches.');
	const rowOn = {};
	for (const row of ROW_IDS) rowOn[row] = emulatesRow(settings.layout, row);
	const swaps = {};
	const effective = {};
	for (const caps of [false, true]) {
		let found = new Set();
		let applied = { mode: 'native', reason: '' };
		if (rowOn.number_row && settings.base) {
			const result = numberRowSwaps(
				session.model,
				settings.number_row,
				settings.edges === true,
				caps
			);
			found = result.swaps;
			applied = result.effective;
		}
		swaps[caps] = found;
		effective[caps] = applied;
	}
	if (
		settings.accented !== undefined &&
		(settings.accented === null || typeof settings.accented !== 'object')
	)
		throw new Error('The accented shortcut choices are a table of letters.');
	session.config = {
		base: settings.base,
		altGr: settings.alt_gr,
		rowOn,
		swaps,
		accented: settings.accented
	};
	session.state = NEUTRAL;
	return effective;
}

/**
 * Drops a pending dead key.
 * @param {object} session
 */
export function reset(session) {
	session.state = NEUTRAL;
}

/**
 * Ends a pending dead key before a text typed outside the layout: its terminator.
 * @param {object} session
 * @returns {string} The printable terminator, '' when none was pending.
 */
export function flush(session) {
	const state = session.state;
	session.state = NEUTRAL;
	if (state === NEUTRAL) return '';
	const terminator = session.model.terminators.get(state);
	return printable(terminator) ? terminator : '';
}

/**
 * Whether a dead key is pending.
 * @param {object} session
 * @returns {boolean}
 */
export function pending(session) {
	return session.state !== NEUTRAL;
}

/**
 * The pending dead key's own character (its terminator), or null at rest.
 * @param {object} session
 * @returns {string|null}
 */
export function pendingText(session) {
	if (session.state === NEUTRAL) return null;
	const terminator = session.model.terminators.get(session.state);
	return printable(terminator) ? terminator : '';
}

function configured(session) {
	if (session.config === null) throw new Error('The emulation session is not configured.');
	return session.config;
}

function rowEmulated(session, code) {
	const row = session.rows.get(code);
	return row === undefined || session.config.rowOn[row] === true;
}

/**
 * The character a Ctrl, Alt or Win chord on a key sends, without changing the session.
 * @param {object} session
 * @param {string} code
 * @param {boolean} ctrl
 * @param {boolean} alt
 * @param {boolean} win
 * @returns {{char: string|null, emulated: boolean}}
 */
function chordChar(session, code, ctrl, alt, win) {
	const config = configured(session);
	if (!(ctrl || alt || win) || !session.model.macCodes.has(code))
		return { char: null, emulated: false };
	if (NATIVE_CHORD_KEYS.has(code) || !config.base || !rowEmulated(session, code))
		return { char: null, emulated: false };
	if (config.accented !== undefined) {
		// The key that types the accented letter unshifted carries its shortcut.
		const model = session.model;
		const base = resolve(
			model,
			model.levels[comboKey(false, false, false)],
			model.macCodes.get(code)
		);
		if (base.kind === 'text' && own(config.accented, base.text))
			return { char: config.accented[base.text], emulated: true };
	}
	const char = shortcutChar(session.model, code, ctrl ? 'ctrl' : alt ? 'alt' : 'win');
	return { char: char === '' ? null : char, emulated: true };
}

/**
 * What the emulation types unshifted on a key from rest, for a legend.
 * @param {object} session - A configured session.
 * @param {string} code
 * @returns {string} '' when the OS layout types that key.
 */
export function legend(session, code) {
	const config = configured(session);
	const mac = session.model.macCodes.get(code);
	if (mac === undefined || !config.base || !rowEmulated(session, code)) return '';
	const shift = config.swaps[false].has(code);
	const resolved = resolve(session.model, session.model.levels[comboKey(shift, false, false)], mac);
	return resolved.kind === 'none' ? '' : resolved.text;
}

function stepLevel(session, mac, shift, caps, option) {
	const model = session.model;
	const [output, next] = step(
		model,
		session.state,
		model.levels[comboKey(shift, caps, option)],
		mac
	);
	session.state = next;
	return { decision: TYPE, text: output };
}

// Completes a pending dead key with what the OS layout types.
function composeNative(session, native) {
	const model = session.model;
	const transitions = model.compositions.get(session.state);
	const composed = native && transitions ? transitions.get(native) : undefined;
	if (composed !== undefined) {
		session.state = composed.next !== '' ? composed.next : NEUTRAL;
		return { decision: TYPE, text: printable(composed.output) ? composed.output : '' };
	}
	const terminator = model.terminators.get(session.state);
	const prefix = printable(terminator) ? terminator : '';
	session.state = NEUTRAL;
	if (native) return { decision: TYPE, text: prefix + native };
	return { decision: TYPE_PASS, text: prefix };
}

/**
 * Decides one physical key press.
 * @param {object} session - A configured session.
 * @param {string} code - The key's KeyboardEvent.code.
 * @param {{shift?: boolean, caps?: boolean, option?: boolean, ctrl?: boolean,
 *   alt?: boolean, win?: boolean}} held - The modifiers down (option = AltGr).
 * @param {string} [native] - What the OS layout types for this press, used only
 *   to complete a pending dead key on a key the emulation leaves to the OS.
 * @returns {{decision: string, text: string|null}} PASS, TYPE, TYPE_PASS or SHORTCUT.
 */
export function decide(session, code, held = {}, native = undefined) {
	const config = configured(session);
	if (DEAD_RESET_KEYS.has(code)) {
		session.state = NEUTRAL;
		return { decision: PASS, text: null };
	}
	const mac = session.model.macCodes.get(code);
	if (mac === undefined) return { decision: PASS, text: null };
	const {
		shift = false,
		caps = false,
		option = false,
		ctrl = false,
		alt = false,
		win = false
	} = held;
	if (ctrl || alt || win) {
		const chord = chordChar(session, code, ctrl, alt, win);
		// An emulated key's chord ends a pending dead key, whatever it sends.
		if (chord.emulated) session.state = NEUTRAL;
		if (chord.char === null) return { decision: PASS, text: null };
		return { decision: SHORTCUT, text: chord.char };
	}
	const emulated = rowEmulated(session, code);
	if (option) {
		if (config.altGr && emulated) return stepLevel(session, mac, shift, caps, true);
		return { decision: PASS, text: null };
	}
	const wasPending = session.state !== NEUTRAL;
	if (config.base && emulated) {
		const swapped = config.swaps[caps === true].has(code) ? !shift : shift;
		return stepLevel(session, mac, swapped, caps, false);
	}
	if (wasPending) return composeNative(session, native);
	return { decision: PASS, text: null };
}
