// packages/features/keyboard-web/src/web/caps_word.js

/**
 * ==============================================================================
 * MODULE: CapsWord (browser)
 * DESCRIPTION:
 * CapsWord for the site's emulator: the next word is typed in capitals and
 * CapsWord ends on its own on what [shortcuts.caps_word] names, a delay
 * without a keystroke, a checked word delimiter, a checked kind of key or a
 * checked pointer kind. The policy is the browser port
 * of _shared/keyboard/engine/caps_word_auto_off.lua (macOS, Linux) and of its
 * AutoHotkey twin; caps_word_session.js runs a session with it.
 *
 * FEATURES & RATIONALE:
 * 1. One catalogue: delimiters, defaults, pointer kinds, the delay's bounds
 *    and the lists of keys come from the generated projection of the shared
 *    files (_generated/web/keyboard_data.js), never from a list kept here.
 * 2. Same answers: the policy replays the drivers' corpus
 *    caps_word/auto_off_vectors.json (test-keyboard-web-corpora.cjs).
 * 3. Pure: no DOM, no timer, no clock. Every call that needs the time takes
 *    it as a parameter.
 * 4. Fail fast: an unknown delimiter key, an undeclared pointer kind or
 *    a missing clock reading throws.
 * 5. The browser's own names: KeyboardEvent.key and pointer events map to the
 *    neutral names the policy speaks, and the map must cover exactly the
 *    declared kinds and listed keys or the module refuses to load.
 * ==============================================================================
 */

import { CAPS_WORD, TERMINATORS } from '../../_generated/web/keyboard_data.js';
import { deepFreeze } from './freeze.js';

// ============================
// ======= 1/ Constants =======
// ============================

const MS_PER_SECOND = 1000;
// Below half a millisecond a positive delay rounds to 0 ms, which would expire
// at once here and mean "never" on the AutoHotkey port: refused, as in Lua.
const SMALLEST_DELAY_MS = 0.5;

/** The [shortcuts.caps_word] defaults of the manifest. */
export const CAPS_WORD_DEFAULTS = deepFreeze(structuredClone(CAPS_WORD.defaults));
/** The declared pointer kinds, in manifest order. */
export const POINTER_KINDS = deepFreeze([...CAPS_WORD.pointer_kinds]);
/** The kinds of key a setting ends CapsWord on, in manifest order. */
export const KEY_KINDS = deepFreeze(Object.keys(CAPS_WORD.defaults.key_kinds));

// Built-in delimiter key -> its characters, from the catalogue only.
const CHARS_BY_KEY = new Map(
	TERMINATORS.filter((def) => !def.separator).map((def) => [def.key, def.chars])
);
// Neutral key name -> its kind; null for a key that waits for the next one.
const KIND_OF_KEY = new Map([
	...CAPS_WORD.deletion_keys.map((key) => [key, 'deletion']),
	...CAPS_WORD.navigation_keys.map((key) => [key, 'navigation']),
	...CAPS_WORD.waiting_keys.map((key) => [key, null])
]);
// Whether a held modifier makes a shortcut: Shift and AltGr choose the character.
const MAKES_SHORTCUT = new Map(
	Object.entries({ shift: false, altgr: false, ctrl: true, alt: true, meta: true })
);
const IDLE = CAPS_WORD.idle_declaration;

/** The neutral name of the CapsLock key. */
export const CAPS_LOCK_KEY = 'caps_lock';

// The neutral name of each KeyboardEvent.key this module listens to: the
// browser's twin of the Linux hook's key names.
const BROWSER_KEY_NAMES = Object.freeze({
	Escape: 'escape',
	Delete: 'delete',
	ArrowUp: 'up',
	ArrowDown: 'down',
	ArrowLeft: 'left',
	ArrowRight: 'right',
	Home: 'home',
	End: 'end',
	PageUp: 'page_up',
	PageDown: 'page_down',
	...Object.fromEntries(Array.from({ length: 12 }, (_, i) => [`F${i + 1}`, `f${i + 1}`])),
	Tab: 'tab',
	Enter: 'enter',
	Backspace: 'backspace',
	CapsLock: CAPS_LOCK_KEY
});

// PointerEvent.button -> declared pointer kind; any other button is "other".
const BUTTON_KIND = Object.freeze({ 0: 'left_click', 1: 'middle_click', 2: 'right_click' });
const OTHER_BUTTON_KIND = 'other_buttons';
const MOTION_KIND = 'pointer_motion';
const GESTURE_KIND = 'gesture';
const MOTION_EVENTS = new Set(['pointermove', 'wheel']);
const GESTURE_EVENTS = new Set(['gesturestart', 'gesturechange', 'touchstart']);

// The browser maps must name exactly what the shared data declares.
(function checkMaps() {
	const mapped = new Set([
		...Object.values(BUTTON_KIND),
		OTHER_BUTTON_KIND,
		MOTION_KIND,
		GESTURE_KIND
	]);
	const declared = new Set(POINTER_KINDS);
	for (const kind of mapped)
		if (!declared.has(kind)) throw new Error(`caps_word: undeclared pointer kind ${kind}`);
	for (const kind of declared)
		if (!mapped.has(kind)) throw new Error(`caps_word: no browser event maps to ${kind}`);
	const names = new Set(Object.values(BROWSER_KEY_NAMES));
	for (const key of [...CAPS_WORD.deletion_keys, ...CAPS_WORD.navigation_keys])
		if (!names.has(key)) throw new Error(`caps_word: no browser key maps to ${key}`);
})();

// ======================================
// ======= 2/ Settings validation =======
// ======================================

const POLICIES = new WeakSet();

/**
 * Whether `key` names a built-in delimiter of the hotstring catalogue.
 * @param {unknown} key Candidate delimiter key.
 * @returns {boolean}
 */
export function isTerminatorKey(key) {
	return typeof key === 'string' && CHARS_BY_KEY.has(key);
}

/**
 * Validates the inactivity delay against its value_schema.json declaration.
 * @param {unknown} value Seconds, 0 = never.
 * @returns {{ok: true} | {ok: false, reason: string}}
 */
export function validateIdleTimeout(value) {
	const refused = { ok: false, reason: 'invalid_idle_timeout' };
	if (typeof value !== 'number' || !Number.isFinite(value)) return refused;
	if (!IDLE.special.includes(value) && (value < IDLE.min || value > IDLE.max)) return refused;
	if (value > 0 && value * MS_PER_SECOND < SMALLEST_DELAY_MS) return refused;
	return { ok: true };
}

/**
 * Validates a stored delimiter list.
 * @param {unknown} value Candidate array of delimiter keys.
 * @returns {{ok: true} | {ok: false, reason: string}}
 */
export function validateTerminators(value) {
	if (!Array.isArray(value)) return { ok: false, reason: 'invalid_terminators' };
	const seen = new Set();
	for (const key of value) {
		if (!isTerminatorKey(key)) return { ok: false, reason: 'unknown_terminator' };
		if (seen.has(key)) return { ok: false, reason: 'duplicate_terminator' };
		seen.add(key);
	}
	return { ok: true };
}

/**
 * Reads the choice of each declared pointer kind.
 * @param {unknown} pointer Pointer kind -> whether it ends CapsWord.
 * @param {readonly string[]} pointerKinds Declared pointer kinds.
 * @returns {{ok: true, kinds: Map<string, boolean>} | {ok: false, reason: string}}
 */
function compilePointer(pointer, pointerKinds) {
	if (pointer === null || typeof pointer !== 'object')
		return { ok: false, reason: 'invalid_pointer' };
	const kinds = new Map();
	for (const kind of pointerKinds) {
		if (typeof kind !== 'string' || kind === '' || kinds.has(kind))
			return { ok: false, reason: 'invalid_pointer_kinds' };
		if (typeof pointer[kind] !== 'boolean') return { ok: false, reason: 'invalid_pointer' };
		kinds.set(kind, pointer[kind]);
	}
	for (const kind of Object.keys(pointer))
		if (!kinds.has(kind)) return { ok: false, reason: 'unknown_pointer_kind' };
	return { ok: true, kinds };
}

/**
 * Reads the choice of each kind of key.
 * @param {unknown} value Kind of key -> whether it ends CapsWord.
 * @returns {{ok: true, kinds: Map<string, boolean>} | {ok: false, reason: string}}
 */
function compileKeyKinds(value) {
	if (value === null || typeof value !== 'object' || Array.isArray(value))
		return { ok: false, reason: 'invalid_key_kinds' };
	for (const kind of KEY_KINDS)
		if (typeof value[kind] !== 'boolean') return { ok: false, reason: 'invalid_key_kinds' };
	if (Object.keys(value).length !== KEY_KINDS.length)
		return { ok: false, reason: 'unknown_key_kind' };
	return { ok: true, kinds: new Map(KEY_KINDS.map((kind) => [kind, value[kind]])) };
}

/**
 * Compiles CapsWord settings into an immutable policy.
 * @param {{idle_timeout_seconds: number, terminators: string[],
 *   pointer: Record<string, boolean>, key_kinds: Record<string, boolean>}} values
 * @param {readonly string[]} [pointerKinds] Declared pointer kinds (default: the manifest's).
 * @returns {{ok: true, policy: object} | {ok: false, reason: string}}
 */
export function compilePolicy(values, pointerKinds = POINTER_KINDS) {
	if (values === null || typeof values !== 'object')
		return { ok: false, reason: 'invalid_settings' };
	if (!Array.isArray(pointerKinds) || pointerKinds.length === 0)
		return { ok: false, reason: 'invalid_pointer_kinds' };
	const idle = validateIdleTimeout(values.idle_timeout_seconds);
	if (!idle.ok) return idle;
	const list = validateTerminators(values.terminators);
	if (!list.ok) return list;
	const pointer = compilePointer(values.pointer, pointerKinds);
	if (!pointer.ok) return pointer;
	const keyKinds = compileKeyKinds(values.key_kinds);
	if (!keyKinds.ok) return keyKinds;
	const chars = new Set();
	for (const key of values.terminators) for (const char of CHARS_BY_KEY.get(key)) chars.add(char);
	const seconds = values.idle_timeout_seconds;
	const policy = Object.freeze({
		idleMs: seconds > 0 ? Math.floor(seconds * MS_PER_SECOND + 0.5) : null,
		keys: new Set(values.terminators),
		chars,
		pointer: pointer.kinds,
		keyKinds: keyKinds.kinds
	});
	POLICIES.add(policy);
	return { ok: true, policy };
}

/** Throws unless `policy` came from compilePolicy(). */
export function requirePolicy(policy) {
	if (!POLICIES.has(policy)) throw new TypeError('caps_word: a compiled policy is required');
}

// =====================================
// ======= 3/ Deactivation rules =======
// =====================================

/**
 * Whether one typed payload ends CapsWord: any of its characters belongs to a
 * checked delimiter (a French spaced punctuation is read character by character).
 * @param {object} policy Compiled policy.
 * @param {unknown} text Characters of one typed event.
 * @returns {boolean}
 */
export function endsOnText(policy, text) {
	requirePolicy(policy);
	if (typeof text !== 'string' || text === '') return false;
	for (const char of text) if (policy.chars.has(char)) return true;
	return false;
}

/**
 * Whether a delimiter key the page handles as a key (Tab, Enter) ends CapsWord.
 * @param {object} policy Compiled policy.
 * @param {string} key Built-in delimiter key.
 * @returns {boolean}
 * @throws {Error} On a key that is no built-in delimiter.
 */
export function endsOnKey(policy, key) {
	requirePolicy(policy);
	if (!isTerminatorKey(key)) throw new Error(`caps_word: unknown delimiter key ${String(key)}`);
	return policy.keys.has(key);
}

/** Whether held modifiers make a shortcut of the key they are held with. */
function makesShortcut(mods) {
	if (!Array.isArray(mods)) throw new TypeError('caps_word: the held modifiers are required');
	for (const name of mods)
		if (!MAKES_SHORTCUT.has(name)) throw new Error(`caps_word: unknown modifier ${String(name)}`);
	return mods.some((name) => MAKES_SHORTCUT.get(name));
}

/**
 * Whether a character key ends CapsWord by the modifiers held with it.
 * @param {object} policy Compiled policy.
 * @param {string[]} mods Neutral modifier names.
 * @returns {boolean}
 */
export function endsOnChord(policy, mods) {
	requirePolicy(policy);
	return makesShortcut(mods) && policy.keyKinds.get('shortcut');
}

/**
 * Whether a key that types no letter ends CapsWord. A deletion stays one under
 * any modifier; another key under Ctrl, Alt or Meta is a shortcut; a bare
 * delimiter key follows its own box.
 * @param {object} policy Compiled policy.
 * @param {string} key Neutral key name.
 * @param {string[]} mods Neutral modifier names held with it.
 * @returns {boolean}
 */
export function endsOnKeystroke(policy, key, mods) {
	requirePolicy(policy);
	if (typeof key !== 'string' || key === '')
		throw new TypeError('caps_word: a named key is required');
	const shortcut = makesShortcut(mods);
	const kind = KIND_OF_KEY.has(key) ? KIND_OF_KEY.get(key) : 'other_key';
	if (kind === null) return false;
	if (kind === 'deletion') return policy.keyKinds.get(kind);
	if (shortcut) return policy.keyKinds.get('shortcut');
	if (isTerminatorKey(key)) return endsOnKey(policy, key);
	return policy.keyKinds.get(kind);
}

/**
 * Whether a pointer event of a declared kind ends CapsWord.
 * @param {object} policy Compiled policy.
 * @param {string} kind Declared pointer kind.
 * @returns {boolean}
 * @throws {Error} On an undeclared kind.
 */
export function endsOnPointer(policy, kind) {
	requirePolicy(policy);
	if (!policy.pointer.has(kind))
		throw new Error(`caps_word: undeclared pointer kind ${String(kind)}`);
	return policy.pointer.get(kind);
}

/**
 * The inactivity delay in milliseconds, or null when CapsWord never times out.
 * @param {object} policy Compiled policy.
 * @returns {number|null}
 */
export function idleDelayMs(policy) {
	requirePolicy(policy);
	return policy.idleMs;
}

/**
 * Whether the delay has passed since the last keystroke.
 * @param {object} policy Compiled policy.
 * @param {number} lastMs Clock of the last keystroke (or the activation).
 * @param {number} nowMs Same clock, now.
 * @returns {boolean}
 */
export function idleExpired(policy, lastMs, nowMs) {
	requirePolicy(policy);
	if (typeof lastMs !== 'number' || typeof nowMs !== 'number')
		throw new TypeError('caps_word: idleExpired needs two clock readings');
	return policy.idleMs !== null && nowMs - lastMs >= policy.idleMs;
}

// ===============================
// ======= 4/ Menu helpers =======
// ===============================

/**
 * The delimiter checkbox rows in catalogue order, separators included.
 * @returns {Array<{key: string, labelKey: string} | {separator: true}>}
 */
export function terminatorRows() {
	return TERMINATORS.map((def) =>
		def.separator ? { separator: true } : { key: def.key, labelKey: def.label_key }
	);
}

/**
 * The delimiter list with `key` checked or unchecked, in catalogue order.
 * @param {string[]} list Valid current list.
 * @param {string} key Built-in delimiter key.
 * @param {boolean} checked Wanted state.
 * @returns {{ok: true, list: string[]} | {ok: false, reason: string}}
 */
export function withTerminator(list, key, checked) {
	const valid = validateTerminators(list);
	if (!valid.ok) return valid;
	if (!isTerminatorKey(key)) return { ok: false, reason: 'unknown_terminator' };
	if (typeof checked !== 'boolean') return { ok: false, reason: 'invalid_state' };
	const wanted = new Set(list);
	if (checked) wanted.add(key);
	else wanted.delete(key);
	return { ok: true, list: [...CHARS_BY_KEY.keys()].filter((k) => wanted.has(k)) };
}

// =================================
// ======= 5/ Browser events =======
// =================================

/**
 * The neutral key name of a KeyboardEvent.key CapsWord listens to.
 * @param {string} key KeyboardEvent.key.
 * @returns {string|null} Null for a key CapsWord ignores (it reaches typeText as text).
 */
export function capsWordKeyName(key) {
	return Object.hasOwn(BROWSER_KEY_NAMES, key) ? BROWSER_KEY_NAMES[key] : null;
}

/**
 * The declared pointer kind of a browser pointer event.
 * @param {{type: string, button?: number, pointerType?: string}} event The event's fields.
 * @returns {string|null} Null for an event of no kind (a release, a leave).
 */
export function pointerKindOfEvent(event) {
	if (event === null || typeof event !== 'object' || typeof event.type !== 'string')
		throw new TypeError('caps_word: a pointer event needs its type');
	if (GESTURE_EVENTS.has(event.type)) return GESTURE_KIND;
	if (
		event.pointerType === 'touch' &&
		(event.type === 'pointerdown' || event.type === 'pointermove')
	)
		return GESTURE_KIND;
	if (MOTION_EVENTS.has(event.type)) return MOTION_KIND;
	if (event.type !== 'pointerdown' && event.type !== 'mousedown') return null;
	if (!Number.isInteger(event.button)) throw new TypeError('caps_word: a press needs its button');
	return Object.hasOwn(BUTTON_KIND, event.button) ? BUTTON_KIND[event.button] : OTHER_BUTTON_KIND;
}

/**
 * Capitals for one typed payload, code point by code point. A letter whose
 * capital is several characters (ß) stays as typed, as a CapsLock level does.
 * A page that types through a layout should type its CapsLock level instead.
 * @param {string} text Typed characters.
 * @returns {string}
 */
export function capsWordText(text) {
	if (typeof text !== 'string') throw new TypeError('caps_word: text must be a string');
	let out = '';
	for (const char of text) {
		const upper = char.toUpperCase();
		out += Array.from(upper).length === 1 ? upper : char;
	}
	return out;
}
