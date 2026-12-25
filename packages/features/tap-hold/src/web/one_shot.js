// packages/features/tap-hold/src/web/one_shot.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold One-Shot Shift (web)
 * DESCRIPTION:
 * The one-shot Shift of the browser tap-hold engine: what arms it, which key
 * spends it and what that key types, as one_shot_shift_core.lua and
 * one_shot_timeout.lua decide on the drivers.
 *
 * FEATURES & RATIONALE:
 * 1. What a key types and how the layout types a text are the caller's
 *    callbacks (keyText, planText), read from the engine state.
 * 2. A text is typed as the strokes the layout has for it, with the level keys
 *    down now lifted around it; a text it cannot type is the caller's to insert.
 * ==============================================================================
 */

import { DOWN, UP, isModifier, press, release, tapKey } from './output.js';

/** @typedef {import('./engine.js').TapHoldEngine} TapHoldEngine */
/** @typedef {import('./engine.js').EngineEvent} EngineEvent */

// ============================
// ======= 1/ Rules ===========
// ============================

// Keys whose press spends an armed one-shot Shift without shifting it
// (one_shot_shift_core.lua SPENT_UNSHIFTED, by the control each key is).
const CONTROL_SPENT_UNSHIFTED = new Set(['backspace', 'enter', 'delete', 'tab', 'escape']);
const CONTROL_OF_KEY = Object.freeze({
	backspace: 'backspace',
	tab: 'tab',
	enter: 'enter',
	NumpadEnter: 'enter',
	escape: 'escape',
	delete: 'delete'
});

// The level keys the engine counts as held (Shift and AltGr).
const LEVEL_KEYS = Object.freeze(['left_shift', 'right_shift', 'alt_gr']);
// The key a planned step presses for its level.
const LEVEL_MODIFIER_KEY = Object.freeze({ shift: 'left_shift', altgr: 'alt_gr' });

// ============================
// ======= 2/ Results =========
// ============================

/**
 * Title case of a key's text: the first letter of each word upper, as the
 * drivers' UnicodeCase.title does for the text one key types.
 * @param {string} text The text.
 * @returns {string} Its title case.
 */
export function titleCase(text) {
	let start = true;
	let out = '';
	for (const char of text.toLowerCase()) {
		if (/\s/u.test(char)) {
			start = true;
			out += char;
		} else if (start) {
			start = false;
			out += char.toUpperCase();
		} else {
			out += char;
		}
	}
	return out;
}

/**
 * Builds what the one-shot Shift types for a character instead of its capital
 * (one_shot_shift.json): the magic key first, then the shared results.
 * @param {import('../../_generated/web/tap_hold_data.js').TapHoldData} defaults The generated TAP_HOLD_DATA.
 * @param {string|null} magicChar The character of the magic key, or null.
 * @returns {(char: string) => (string|null)} The lookup.
 */
export function createOneShotResult(defaults, magicChar) {
	const table = defaults && defaults.one_shot_shift;
	if (!table || typeof table.results !== 'object')
		throw new TypeError('the data has no one_shot_shift table');
	if (magicChar !== null && (typeof magicChar !== 'string' || magicChar === '')) {
		throw new TypeError('magicChar must be a character or null');
	}
	return (char) => {
		if (magicChar !== null && char === magicChar) return table.magic_key_result;
		return Object.prototype.hasOwnProperty.call(table.results, char) ? table.results[char] : null;
	};
}

// ============================
// ======= 3/ One-shot ========
// ============================

/**
 * Arms the one-shot Shift until its timeout (0: no limit).
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {number} now
 */
export function armOneShot(self, out, now) {
	self.oneShotUntil = self.oneShotTimeoutMs === 0 ? Infinity : now + self.oneShotTimeoutMs;
	out.push({ type: 'one_shot_shift', until: self.oneShotUntil });
}

/**
 * Takes the one-shot Shift back from every key it still wraps.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @returns {boolean} Whether a Shift went up.
 */
export function spendOneShotShift(self, out) {
	let spent = false;
	for (const [key, state] of self.oneShotKeys) {
		if (state === 'shift') {
			self.oneShotKeys.set(key, 'spent');
			release(self, out, 'left_shift');
			spent = true;
		}
	}
	return spent;
}

/**
 * Whether Caps Lock is locked now.
 * @param {TapHoldEngine} self
 * @returns {boolean}
 */
function capsLocked(self) {
	return self.capsLocked !== null && self.capsLocked() === true;
}

/**
 * Whether the layout types a text with Shift and one key alone.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} text
 * @returns {boolean}
 */
function isShiftOfKey(self, key, text) {
	if (capsLocked(self)) return false;
	const steps = self.planText(text);
	if (!steps || steps.length !== 1) return false;
	const [step] = steps;
	return step.key === key && step.mods.length === 1 && step.mods[0] === 'shift';
}

/**
 * Decides what an armed one-shot Shift does with a key going down
 * (one_shot_shift_core.lua resolve).
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {number} now
 * @returns {[null] | ['shift'|'text', string]} The verdict and its text.
 */
export function takeOneShot(self, key, now) {
	if (self.oneShotUntil === null) return [null];
	if (isModifier(self, key) || key === 'caps_lock') return [null];
	if (CONTROL_SPENT_UNSHIFTED.has(CONTROL_OF_KEY[key])) {
		self.oneShotUntil = null;
		return [null];
	}
	const text = self.keyText(key);
	if (typeof text !== 'string' || text === '') return [null];
	const armed = now <= self.oneShotUntil;
	self.oneShotUntil = null;
	if (!armed) return [null];
	const special = self.oneShotResult(text);
	if (typeof special === 'string') return ['text', special];
	const title = self.titleCase(text);
	if (title === text) return [null];
	return [isShiftOfKey(self, key, title) ? 'shift' : 'text', title];
}

/**
 * The level keys down now (Shift, AltGr), the hand's or a hold's.
 * @param {TapHoldEngine} self
 * @returns {string[]}
 */
export function heldLevelKeys(self) {
	return LEVEL_KEYS.filter((key) => self.passedDown.has(key) || self.keyRefs.has(key));
}

/**
 * Types a text as the strokes the layout has for it, each on its own level,
 * with the level keys down now lifted around it; a text the layout cannot
 * type is handed to the caller.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} text
 */
export function typeText(self, out, text) {
	const steps = self.planText(text);
	if (!steps) {
		out.push({ type: 'text', text });
		return;
	}
	const lifted = heldLevelKeys(self);
	for (const key of lifted) out.push({ type: UP, key, handoff: 'suspended' });
	const locked = capsLocked(self);
	if (locked) tapKey(self, out, 'caps_lock');
	for (const step of steps) {
		const mods = step.mods.map((name) => {
			const key = LEVEL_MODIFIER_KEY[name];
			if (!key) throw new RangeError(`no key for the level modifier ${name}`);
			return key;
		});
		for (const mod of mods) out.push({ type: DOWN, key: mod });
		tapKey(self, out, step.key);
		for (let index = mods.length - 1; index >= 0; index--) out.push({ type: UP, key: mods[index] });
	}
	if (locked) tapKey(self, out, 'caps_lock');
	for (let index = lifted.length - 1; index >= 0; index--) {
		out.push({ type: DOWN, key: lifted[index], handoff: 'restored' });
	}
}

/**
 * Types the key a tap stands for, as the same key pressed by hand would reach
 * an armed one-shot Shift.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 * @param {number} now
 */
export function typeTap(self, out, key, now) {
	const [verdict, text] = takeOneShot(self, key, now);
	if (verdict === 'text') {
		typeText(self, out, /** @type {string} */ (text));
		return;
	}
	if (verdict === 'shift') press(self, out, 'left_shift');
	tapKey(self, out, key);
	if (verdict === 'shift') release(self, out, 'left_shift');
}
