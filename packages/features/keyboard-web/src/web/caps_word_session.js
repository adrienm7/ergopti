// packages/features/keyboard-web/src/web/caps_word_session.js

/**
 * ==============================================================================
 * MODULE: CapsWord Session (browser)
 * DESCRIPTION:
 * One running CapsWord: off until activated, it types in capitals and ends
 * itself on what its policy (caps_word.js) names. It follows
 * linux/shortcuts/engine/manager.lua.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: no timer, no clock. Every call that needs the time takes it as a
 *    parameter; the page schedules tick() at deadline().
 * 2. The delay is checked before each keystroke, so a page whose timer was
 *    throttled still ends the session on time.
 * 3. Fail fast: a missing clock reading or a second activation throws.
 * ==============================================================================
 */

import {
	CAPS_LOCK_KEY,
	capsWordText,
	endsOnKeystroke,
	endsOnPointer,
	endsOnText,
	idleDelayMs,
	idleExpired,
	isTerminatorKey,
	requirePolicy
} from './caps_word.js';
import { deepFreeze } from './freeze.js';

// ============================
// ======= 1/ Constants =======
// ============================

/** Stable reasons a session ends with. */
export const CAPS_WORD_END = deepFreeze({
	SWITCHED_OFF: 'switched_off',
	IDLE: 'idle_timeout',
	DELIMITER: 'delimiter',
	DELIMITER_KEY: 'delimiter_key',
	KEY: 'key',
	CAPS_LOCK: 'caps_lock',
	POINTER: 'pointer'
});

const NOT_ENDED = Object.freeze({ ended: false, reason: null });

/**
 * @typedef {object} CapsWordState
 * @property {object} policy The compiled policy.
 * @property {boolean} active Whether CapsWord is on.
 * @property {number|null} lastMs Clock of the last keystroke (or the activation).
 */

/** @typedef {{ended: boolean, reason: string|null}} CapsWordEnding */

// ============================
// ======= 2/ Steps ===========
// ============================

function requireClock(nowMs) {
	if (typeof nowMs !== 'number' || !Number.isFinite(nowMs))
		throw new TypeError('caps_word: a clock reading in milliseconds is required');
}

/**
 * Ends the session.
 * @param {CapsWordState} state
 * @param {string} reason One of CAPS_WORD_END.
 * @returns {CapsWordEnding}
 */
function end(state, reason) {
	state.active = false;
	state.lastMs = null;
	return Object.freeze({ ended: true, reason });
}

/**
 * Switches CapsWord on.
 * @param {CapsWordState} state
 * @param {number} nowMs Clock reading.
 * @throws {Error} When already on.
 */
function activate(state, nowMs) {
	requireClock(nowMs);
	if (state.active) throw new Error('caps_word: the session is already active');
	state.active = true;
	state.lastMs = nowMs;
}

/**
 * Stamps a keystroke, ending the session first when the delay before it ran out.
 * @param {CapsWordState} state
 * @param {number} nowMs Clock reading.
 * @returns {CapsWordEnding|null} The ending, or null.
 */
function stamp(state, nowMs) {
	requireClock(nowMs);
	if (idleExpired(state.policy, state.lastMs, nowMs)) return end(state, CAPS_WORD_END.IDLE);
	state.lastMs = nowMs;
	return null;
}

/**
 * One typed payload: a checked delimiter ends CapsWord and is typed as is;
 * anything else is typed in capitals while CapsWord is on.
 * @param {CapsWordState} state
 * @param {string} text Characters of one typed event.
 * @param {number} nowMs Clock reading.
 * @returns {{text: string, ended: boolean, reason: string|null}}
 */
function typeText(state, text, nowMs) {
	if (typeof text !== 'string') throw new TypeError('caps_word: text must be a string');
	if (!state.active) return { text, ...NOT_ENDED };
	const idle = stamp(state, nowMs);
	if (idle) return { text, ...idle };
	if (endsOnText(state.policy, text)) return { text, ...end(state, CAPS_WORD_END.DELIMITER) };
	return { text: capsWordText(text), ...NOT_ENDED };
}

/**
 * One key that types no text, by its neutral name (capsWordKeyName()).
 * @param {CapsWordState} state
 * @param {string} name Neutral key name.
 * @param {number} nowMs Clock reading.
 * @param {string[]} [mods] Neutral modifier names held with it.
 * @returns {CapsWordEnding}
 */
function pressKey(state, name, nowMs, mods = []) {
	if (typeof name !== 'string' || name === '') throw new TypeError('caps_word: key name required');
	if (!state.active) return NOT_ENDED;
	if (name === CAPS_LOCK_KEY) return end(state, CAPS_WORD_END.CAPS_LOCK);
	const idle = stamp(state, nowMs);
	if (idle) return idle;
	if (!endsOnKeystroke(state.policy, name, mods)) return NOT_ENDED;
	return end(state, isTerminatorKey(name) ? CAPS_WORD_END.DELIMITER_KEY : CAPS_WORD_END.KEY);
}

/**
 * A pointer event of a declared kind (pointerKindOfEvent()).
 * @param {CapsWordState} state
 * @param {string|null} kind Declared kind, null for an event of no kind.
 * @returns {CapsWordEnding}
 */
function pointer(state, kind) {
	if (!state.active || kind === null) return NOT_ENDED;
	return endsOnPointer(state.policy, kind) ? end(state, CAPS_WORD_END.POINTER) : NOT_ENDED;
}

/**
 * The timer's check.
 * @param {CapsWordState} state
 * @param {number} nowMs Clock reading.
 * @returns {CapsWordEnding}
 */
function tick(state, nowMs) {
	requireClock(nowMs);
	if (!state.active || !idleExpired(state.policy, state.lastMs, nowMs)) return NOT_ENDED;
	return end(state, CAPS_WORD_END.IDLE);
}

// ============================
// ======= 3/ Session =========
// ============================

/**
 * Creates one CapsWord session owner, off until activate().
 * @param {object} policy Compiled policy (compilePolicy().policy).
 * @returns The session: activate, deactivate, toggle, setPolicy,
 *   typeText, pressKey, pointer, tick, deadline and the `active` flag.
 */
export function createCapsWord(policy) {
	requirePolicy(policy);
	/** @type {CapsWordState} */
	const state = { policy, active: false, lastMs: null };
	return Object.freeze({
		/** Whether CapsWord is on: the page types the CapsLock level meanwhile. */
		get active() {
			return state.active;
		},
		/** Switches CapsWord on. @param {number} nowMs @returns {void} */
		activate: (nowMs) => activate(state, nowMs),
		/** Switches CapsWord off. @param {string} [reason] @returns {CapsWordEnding} */
		deactivate: (reason = CAPS_WORD_END.SWITCHED_OFF) =>
			state.active ? end(state, reason) : NOT_ENDED,
		/** Menu, shortcut or tap action. @param {number} nowMs @returns {boolean} Whether it is now on. */
		toggle(nowMs) {
			if (state.active) end(state, CAPS_WORD_END.SWITCHED_OFF);
			else activate(state, nowMs);
			return state.active;
		},
		/** Applies new settings to the running session, as Linux does. @param {object} next */
		setPolicy(next) {
			requirePolicy(next);
			state.policy = next;
		},
		/**
		 * What one typed payload becomes, and whether it ends CapsWord.
		 * @param {string} text
		 * @param {number} nowMs
		 * @returns {{text: string, ended: boolean, reason: string|null}}
		 */
		typeText: (text, nowMs) => typeText(state, text, nowMs),
		/**
		 * One key that types no text (capsWordKeyName()).
		 * @param {string} name
		 * @param {number} nowMs
		 * @param {string[]} [mods]
		 * @returns {CapsWordEnding}
		 */
		pressKey: (name, nowMs, mods) => pressKey(state, name, nowMs, mods),
		/** A pointer event. @param {string|null} kind @returns {CapsWordEnding} */
		pointer: (kind) => pointer(state, kind),
		/** The timer's check. @param {number} nowMs @returns {CapsWordEnding} */
		tick: (nowMs) => tick(state, nowMs),
		/** When to call tick(): a clock reading, or null when nothing will expire. */
		deadline() {
			const delay = idleDelayMs(state.policy);
			return state.active && delay !== null ? state.lastMs + delay : null;
		}
	});
}
