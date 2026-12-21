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
 *    compile time, never on a key.
 * ==============================================================================
 */

import { ROW_IDS, emulatesRow, rowKeys } from './rows_policy.js';
import {
	edgesAvailability,
	effectiveNumberRow,
	numberRowAvailability
} from './number_row_policy.js';

// ============================
// ======= 1/ Constants =======
// ============================

/** The dead-key state of a layout at rest (Apple TN2056). */
export const NEUTRAL = 'none';

/** What a press decides. */
export const PASS = 'pass'; // the OS types the key itself
export const TYPE = 'type'; // the press is consumed and the text (maybe '') typed
export const TYPE_PASS = 'type_pass'; // the text is typed, then the key itself reaches the OS
export const SHORTCUT = 'shortcut'; // the chord keeps its modifiers on the key typing the text

// Longest baseMapSet chain followed, as the Windows parser.
const MAX_BASE_DEPTH = 8;

/** Keys that end a pending dead key without typing through the layout. */
export const DEAD_RESET_KEYS = Object.freeze(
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

/** The space bar's chords stay native: Cmd/Win/Ctrl+Space are system shortcuts. */
export const NATIVE_CHORD_KEYS = Object.freeze(new Set(['Space']));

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

// The eight Shift/CapsLock/Option combinations, in the order levels are keyed.
const COMBOS = [];
for (const shift of [false, true])
	for (const caps of [false, true])
		for (const option of [false, true]) COMBOS.push({ shift, caps, option });

/**
 * The level key of a combination: "s", "c" and "o" for each modifier held.
 * @param {boolean} shift
 * @param {boolean} caps
 * @param {boolean} option
 * @returns {string}
 */
export function comboKey(shift, caps, option) {
	return (shift ? 's' : '') + (caps ? 'c' : '') + (option ? 'o' : '');
}

const own = (object, key) => Object.prototype.hasOwnProperty.call(object, key);

// ============================
// ======= 2/ Text Helpers ====
// ============================

// C0 and C1 control characters (Kalamine marks unused keys with U+0010).
const CONTROL = /[\u0000-\u001f\u007f-\u009f]/u;

/**
 * Whether a text types something visible: not empty and free of control characters.
 * @param {unknown} text
 * @returns {boolean}
 */
export function printable(text) {
	return typeof text === 'string' && text !== '' && !CONTROL.test(text);
}

// ============================
// ======= 3/ Compilation =====
// ============================

/**
 * The keyMap index the layout selects when exactly `pressed` modifiers are down.
 * @param {object} model - A compiled model.
 * @param {Record<string, boolean>} pressed - Modifier tokens held (shift, caps, option, command, control).
 * @returns {number}
 */
export function keyMapIndex(model, pressed) {
	for (const select of model.selects) {
		for (const modifier of select.modifiers) {
			let matches = true;
			for (const name of modifier.required)
				if (!pressed[name]) {
					matches = false;
					break;
				}
			if (matches)
				for (const name of Object.keys(pressed))
					if (pressed[name] && !modifier.required.has(name) && !modifier.optional.has(name)) {
						matches = false;
						break;
					}
			if (matches) return select.index;
		}
	}
	return model.defaultIndex;
}

function keyEntry(model, index, code) {
	let set = model.mapSet;
	let at = index;
	for (let depth = 0; depth < MAX_BASE_DEPTH; depth += 1) {
		const maps = model.sets.get(set);
		if (maps === undefined) throw new Error(`The .keylayout keyMapSet '${set}' is not defined.`);
		const keys = maps.get(at);
		const entry = keys && keys.get(code);
		if (entry !== undefined) return entry;
		const bases = model.bases.get(set);
		const base = bases && bases.get(at);
		if (base === undefined) return null;
		set = base.set;
		at = base.index;
	}
	throw new Error('The .keylayout keyMap base chain is too deep.');
}

const NONE = Object.freeze({ kind: 'none', text: '', state: '', action: '' });

/**
 * What `code` types in keyMap `index` from the neutral state.
 * @param {object} model
 * @param {number} index
 * @param {number} code - macOS key code.
 * @returns {{kind: 'none'|'text'|'dead', text: string, state: string, action: string}}
 */
export function resolve(model, index, code) {
	const entry = keyEntry(model, index, code);
	if (entry === null) return NONE;
	if (entry.output !== undefined) {
		if (printable(entry.output)) return { kind: 'text', text: entry.output, state: '', action: '' };
		return NONE;
	}
	const action = model.actions.get(entry.action);
	if (action === undefined)
		throw new Error(`A .keylayout key uses the undefined action '${entry.action}'.`);
	const when = action.get(NEUTRAL);
	if (when === undefined) return { kind: 'none', text: '', state: '', action: entry.action };
	if (when.next !== '') {
		const alone = model.terminators.get(when.next);
		return {
			kind: 'dead',
			text: alone !== undefined && alone !== '' ? alone : entry.action,
			state: when.next,
			action: entry.action
		};
	}
	if (printable(when.output))
		return { kind: 'text', text: when.output, state: '', action: entry.action };
	return { kind: 'none', text: '', state: '', action: entry.action };
}

/**
 * One keystroke of the dead-key state machine, as macOS runs it.
 * @param {object} model
 * @param {string} state - Current state (NEUTRAL at rest).
 * @param {number} index - keyMap index of the modifiers held.
 * @param {number} code - macOS key code.
 * @returns {[string, string]} The text to type ('' while a dead key is pending), the next state.
 */
export function step(model, state, index, code) {
	let pending = '';
	if (state !== NEUTRAL) {
		const entry = keyEntry(model, index, code);
		if (entry !== null && entry.action !== undefined) {
			const action = model.actions.get(entry.action);
			const when = action && action.get(state);
			if (when !== undefined) {
				const output = printable(when.output) ? when.output : '';
				return [output, when.next !== '' ? when.next : NEUTRAL];
			}
		}
		const terminator = model.terminators.get(state);
		pending = printable(terminator) ? terminator : '';
	}
	const resolved = resolve(model, index, code);
	if (resolved.kind === 'dead') return [pending, resolved.state];
	return [pending + resolved.text, NEUTRAL];
}

// Native base characters address the layout's actions by their neutral output,
// never by the physical position: a key left to the OS still completes a
// pending dead key.
function buildCompositions(model) {
	const result = new Map();
	for (const [id, action] of model.actions) {
		const neutral = action.get(NEUTRAL);
		if (neutral === undefined || neutral.next !== '' || !printable(neutral.output)) continue;
		const text = neutral.output;
		for (const [state, when] of action) {
			if (state === NEUTRAL) continue;
			if (!result.has(state)) result.set(state, new Map());
			const previous = result.get(state).get(text);
			if (
				previous !== undefined &&
				(previous.output !== when.output || previous.next !== when.next)
			)
				throw new Error(
					`The layout has an ambiguous native composition of '${text}' in state ${state} (action ${id}).`
				);
			result.get(state).set(text, { output: when.output, next: when.next });
		}
	}
	return result;
}

/**
 * The macOS key code each physical key has under a layout's keycode convention.
 * @param {{conventions: string[], keys: {code: string, mac: number|Record<string, number>}[]}} keycodes
 *   The decoded _shared/layouts/data/mac_keycodes.json (or its web projection).
 * @param {string} convention - "iso" or "ansi".
 * @returns {Map<string, number>} KeyboardEvent.code -> macOS key code.
 */
export function macCodes(keycodes, convention) {
	if (!keycodes || !Array.isArray(keycodes.conventions) || !Array.isArray(keycodes.keys))
		throw new Error('The emulation needs the shared macOS keycode table.');
	if (!keycodes.conventions.includes(convention))
		throw new Error(`Unknown keycode convention '${convention}'.`);
	const codes = new Map();
	for (const key of keycodes.keys) {
		const mac =
			key && typeof key.mac === 'object' && key.mac !== null ? key.mac[convention] : key && key.mac;
		if (!key || typeof key.code !== 'string' || typeof mac !== 'number')
			throw new Error('The macOS keycode table holds a malformed key.');
		codes.set(key.code, mac);
	}
	return codes;
}

/**
 * Compiles a canonical .keylayout into the lookup model the keystroke path walks.
 * @param {object} canonical - Schema-1 canonical form (keyviz readKeylayout).
 * @param {object} keycodes - The macOS keycode table.
 * @param {string} convention - The layout's keycode_convention.
 * @param {{composer?: boolean}} [options] - composer: the composed layout,
 *   whose Ctrl and Alt chords read their own keyMap.
 * @returns {object} The compiled model.
 */
export function compile(canonical, keycodes, convention, options = {}) {
	if (!canonical || canonical.schema !== 1)
		throw new Error('The emulation needs a canonical .keylayout (schema 1).');
	const model = {
		name: canonical.name,
		mapSet: canonical.map_set,
		defaultIndex: canonical.default_index,
		selects: [],
		sets: new Map(),
		bases: new Map(),
		actions: new Map(),
		terminators: new Map(),
		levels: {},
		macCodes: null,
		compositions: null
	};
	for (const select of canonical.selects)
		model.selects.push({
			index: select.index,
			modifiers: select.modifiers.map((modifier) => ({
				required: new Set(modifier.required),
				optional: new Set(modifier.optional)
			}))
		});
	for (const set of canonical.key_map_sets) {
		const maps = new Map();
		model.sets.set(set.id, maps);
		for (const keyMap of set.key_maps) {
			const keys = new Map();
			maps.set(keyMap.index, keys);
			for (const key of keyMap.keys)
				keys.set(
					key.code,
					key.output !== undefined ? { output: key.output } : { action: key.action }
				);
			if (keyMap.base !== undefined) {
				if (!model.bases.has(set.id)) model.bases.set(set.id, new Map());
				model.bases
					.get(set.id)
					.set(keyMap.index, { set: keyMap.base.set, index: keyMap.base.index });
			}
		}
	}
	for (const action of canonical.actions) {
		const states = new Map();
		model.actions.set(action.id, states);
		for (const when of action.whens)
			states.set(when.state, { output: when.output ?? '', next: when.next ?? '' });
	}
	for (const terminator of canonical.terminators)
		model.terminators.set(terminator.state, terminator.output);
	model.macCodes = macCodes(keycodes, convention);
	for (const combo of COMBOS) {
		const pressed = {};
		if (combo.shift) pressed.shift = true;
		if (combo.caps) pressed.caps = true;
		if (combo.option) pressed.option = true;
		model.levels[comboKey(combo.shift, combo.caps, combo.option)] = keyMapIndex(model, pressed);
	}
	model.levels.command = keyMapIndex(model, { command: true });
	// A registry layout types every chord from its Command level; the composed
	// layout selects a keyMap of its own for Ctrl and Alt.
	model.levels.win = model.levels.command;
	model.levels.ctrl = model.levels.command;
	model.levels.alt = model.levels.command;
	if (options && options.composer === true) {
		const ctrl = keyMapIndex(model, { control: true });
		if (ctrl !== model.defaultIndex) model.levels.ctrl = ctrl;
		const alt = keyMapIndex(model, { option: true, command: true });
		if (alt !== model.defaultIndex) model.levels.alt = alt;
	}
	// Resolve every key of every level once: a broken action or chain raises
	// here, at load, never inside a key handler.
	for (const index of Object.values(model.levels))
		for (const code of model.macCodes.values()) resolve(model, index, code);
	model.compositions = buildCompositions(model);
	return model;
}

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
export function shortcutChar(model, code, modifier) {
	const mac = model.macCodes.get(code);
	const index = model.levels[modifier];
	if (mac === undefined || index === undefined) return '';
	const resolved = resolve(model, index, mac);
	if (resolved.kind !== 'text') return '';
	return firstCodePoint(resolved.text) === resolved.text ? resolved.text : '';
}

// ============================
// ======= 4/ Session =========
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
		if (
			!choice ||
			typeof choice !== 'object' ||
			(choice.letter !== undefined && choice.letter !== null && typeof choice.letter !== 'string')
		)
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
export function chordChar(session, code, ctrl, alt, win) {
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
