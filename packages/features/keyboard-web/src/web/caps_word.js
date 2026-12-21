// packages/features/keyboard-web/src/web/caps_word.js

/**
 * ==============================================================================
 * MODULE: CapsWord (browser)
 * DESCRIPTION:
 * CapsWord for the site's emulator: the next word is typed in capitals and
 * CapsWord ends on its own on what [shortcuts.caps_word] names, a delay
 * without a keystroke, a checked word delimiter, a checked pointer kind, or
 * one of the editing keys that always end it. The policy is the browser port
 * of _shared/keyboard/engine/caps_word_auto_off.lua (macOS, Linux) and of its
 * AutoHotkey twin; the session follows linux/shortcuts/engine/manager.lua.
 *
 * FEATURES & RATIONALE:
 * 1. One catalogue: delimiters, defaults, pointer kinds, the delay's bounds
 *    and the fixed exit keys come from the generated projection of the shared
 *    files (_generated/web/keyboard_data.js), never from a list kept here.
 * 2. Same answers: the policy replays the drivers' corpus
 *    caps_word/auto_off_vectors.json (tools/test/test-keyboard-web-corpora.cjs).
 * 3. Pure: no DOM, no timer, no clock. Every call that needs the time takes
 *    it as a parameter; the page schedules tick() at deadline().
 * 4. Fail fast: an unknown delimiter key, an undeclared pointer kind, a
 *    missing clock reading or a second activation throws.
 * 5. The browser's own names: KeyboardEvent.key and pointer events map to the
 *    neutral names the policy speaks, and the map must cover exactly the
 *    declared kinds and fixed exit keys or the module refuses to load.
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
/** The editing and navigation keys that always end CapsWord (neutral names). */
export const FIXED_EXIT_KEYS = deepFreeze([...CAPS_WORD.fixed_exit_keys]);

/** Stable reasons a session ends with. */
export const CAPS_WORD_END = deepFreeze({
	SWITCHED_OFF: 'switched_off',
	IDLE: 'idle_timeout',
	DELIMITER: 'delimiter',
	DELIMITER_KEY: 'delimiter_key',
	FIXED_EXIT_KEY: 'fixed_exit_key',
	CAPS_LOCK: 'caps_lock',
	POINTER: 'pointer'
});

// Built-in delimiter key -> its characters, from the catalogue only.
const CHARS_BY_KEY = new Map(
	TERMINATORS.filter((def) => !def.separator).map((def) => [def.key, def.chars])
);
const FIXED_EXIT_SET = new Set(FIXED_EXIT_KEYS);
const IDLE = CAPS_WORD.idle_declaration;

// The neutral name of each KeyboardEvent.key this module listens to: the
// browser's twin of the Linux hook's key names. Backspace keeps CapsWord.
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
	CapsLock: 'caps_lock'
});
const CAPS_LOCK_KEY = 'caps_lock';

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
	for (const key of FIXED_EXIT_KEYS)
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
 * Whether `key` is one of the editing keys that always end CapsWord.
 * @param {unknown} key Neutral key name (FIXED_EXIT_KEYS spelling).
 * @returns {boolean}
 */
export function isFixedExitKey(key) {
	return typeof key === 'string' && FIXED_EXIT_SET.has(key);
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
 * Compiles CapsWord settings into an immutable policy.
 * @param {{idle_timeout_seconds: number, terminators: string[], pointer: Record<string, boolean>}} values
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
	const pointer = values.pointer;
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
	const chars = new Set();
	for (const key of values.terminators) for (const char of CHARS_BY_KEY.get(key)) chars.add(char);
	const seconds = values.idle_timeout_seconds;
	const policy = Object.freeze({
		idleMs: seconds > 0 ? Math.floor(seconds * MS_PER_SECOND + 0.5) : null,
		keys: new Set(values.terminators),
		chars,
		pointer: kinds
	});
	POLICIES.add(policy);
	return { ok: true, policy };
}

/** Throws unless `policy` came from compilePolicy(). */
function requirePolicy(policy) {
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

// ==========================
// ======= 6/ Session =======
// ==========================

function requireClock(nowMs) {
	if (typeof nowMs !== 'number' || !Number.isFinite(nowMs))
		throw new TypeError('caps_word: a clock reading in milliseconds is required');
}

const NOT_ENDED = Object.freeze({ ended: false, reason: null });

/**
 * Creates one CapsWord session owner, off until activate().
 * @param {object} policy Compiled policy (compilePolicy().policy).
 * @returns {object} The session: activate, deactivate, toggle, setPolicy,
 *   typeText, pressKey, pointer, tick, deadline and the `active` flag.
 */
export function createCapsWord(policy) {
	requirePolicy(policy);
	let current = policy;
	let active = false;
	let lastMs = null;

	const end = (reason) => {
		active = false;
		lastMs = null;
		return Object.freeze({ ended: true, reason });
	};
	// Stamps a keystroke, ending the session first when the delay before it ran out.
	const stamp = (nowMs) => {
		requireClock(nowMs);
		if (idleExpired(current, lastMs, nowMs)) return end(CAPS_WORD_END.IDLE);
		lastMs = nowMs;
		return null;
	};

	return Object.freeze({
		/** Whether CapsWord is on: the page types the CapsLock level meanwhile. */
		get active() {
			return active;
		},
		/** Switches CapsWord on. @param {number} nowMs @throws {Error} When already on. */
		activate(nowMs) {
			requireClock(nowMs);
			if (active) throw new Error('caps_word: the session is already active');
			active = true;
			lastMs = nowMs;
		},
		/** Switches CapsWord off. @param {string} [reason] @returns {{ended: boolean, reason: string|null}} */
		deactivate(reason = CAPS_WORD_END.SWITCHED_OFF) {
			return active ? end(reason) : NOT_ENDED;
		},
		/** Menu, shortcut or tap action. @param {number} nowMs @returns {boolean} Whether it is now on. */
		toggle(nowMs) {
			if (active) end(CAPS_WORD_END.SWITCHED_OFF);
			else this.activate(nowMs);
			return active;
		},
		/** Applies new settings to the running session, as Linux does. @param {object} next */
		setPolicy(next) {
			requirePolicy(next);
			current = next;
		},
		/**
		 * One typed payload: a checked delimiter ends CapsWord and is typed as is;
		 * anything else is typed in capitals while CapsWord is on.
		 * @param {string} text Characters of one typed event.
		 * @param {number} nowMs Clock reading.
		 * @returns {{text: string, ended: boolean, reason: string|null}}
		 */
		typeText(text, nowMs) {
			if (typeof text !== 'string') throw new TypeError('caps_word: text must be a string');
			if (!active) return { text, ...NOT_ENDED };
			const idle = stamp(nowMs);
			if (idle) return { text, ...idle };
			if (endsOnText(current, text)) return { text, ...end(CAPS_WORD_END.DELIMITER) };
			return { text: capsWordText(text), ...NOT_ENDED };
		},
		/**
		 * One key that types no text, by its neutral name (capsWordKeyName()).
		 * @param {string} name Neutral key name.
		 * @param {number} nowMs Clock reading.
		 * @returns {{ended: boolean, reason: string|null}}
		 */
		pressKey(name, nowMs) {
			if (typeof name !== 'string' || name === '')
				throw new TypeError('caps_word: key name required');
			if (!active) return NOT_ENDED;
			if (name === CAPS_LOCK_KEY) return end(CAPS_WORD_END.CAPS_LOCK);
			const idle = stamp(nowMs);
			if (idle) return idle;
			if (isFixedExitKey(name)) return end(CAPS_WORD_END.FIXED_EXIT_KEY);
			if (isTerminatorKey(name) && endsOnKey(current, name))
				return end(CAPS_WORD_END.DELIMITER_KEY);
			return NOT_ENDED;
		},
		/**
		 * A pointer event of a declared kind (pointerKindOfEvent()).
		 * @param {string|null} kind Declared kind, null for an event of no kind.
		 * @returns {{ended: boolean, reason: string|null}}
		 */
		pointer(kind) {
			if (!active || kind === null) return NOT_ENDED;
			return endsOnPointer(current, kind) ? end(CAPS_WORD_END.POINTER) : NOT_ENDED;
		},
		/** The timer's check. @param {number} nowMs @returns {{ended: boolean, reason: string|null}} */
		tick(nowMs) {
			requireClock(nowMs);
			if (!active || !idleExpired(current, lastMs, nowMs)) return NOT_ENDED;
			return end(CAPS_WORD_END.IDLE);
		},
		/** When to call tick(): a clock reading, or null when nothing will expire. */
		deadline() {
			return active && current.idleMs !== null ? lastMs + current.idleMs : null;
		}
	});
}
