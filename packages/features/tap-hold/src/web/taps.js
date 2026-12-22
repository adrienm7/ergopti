// packages/features/tap-hold/src/web/taps.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Taps (web)
 * DESCRIPTION:
 * Runs the tap of a tap-hold key: a key, the one-shot Shift, a catalogue
 * action, or what the thumb Backspace and Tab type under the keys held.
 *
 * FEATURES & RATIONALE:
 * 1. The thumb Backspace and Tab taps type what Windows' BackSpaceLogic types
 *    under the keys held (thumb_backspace_vectors.json).
 * 2. A tap that is a single key reaches an armed one-shot Shift as the same key
 *    pressed by hand does.
 * ==============================================================================
 */

import { KEY_TAPS } from './bindings.js';
import { armOneShot, heldLevelKeys, typeTap } from './one_shot.js';
import { DOWN, UP, tapKey } from './output.js';

/** @typedef {import('./engine.js').TapHoldEngine} TapHoldEngine */
/** @typedef {import('./engine.js').EngineEvent} EngineEvent */

// ============================
// ======= 1/ Rules ===========
// ============================

// The usual shortcut modifier keys.
const SHORTCUT_KEYS = Object.freeze(['left_ctrl', 'right_ctrl', 'left_alt', 'win', 'MetaRight']);

const ARROW_RIGHT = 'ArrowRight';

// =============================
// ======= 2/ Thumb taps =======
// =============================

/**
 * Every modifier key down now, minus those `out` already lifts.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @returns {string[]}
 */
function heldModifierKeys(self, out) {
	const keys = heldLevelKeys(self);
	for (const key of SHORTCUT_KEYS)
		if (self.passedDown.has(key) || self.keyRefs.has(key)) keys.push(key);
	const last = new Map();
	for (const event of out) if (event.key) last.set(event.key, event.type);
	return [...new Set(keys)].filter((key) => last.get(key) !== UP);
}

/**
 * Types keystrokes with only their own modifiers (Windows' TextPressKey).
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {{ctrl: boolean, shift?: boolean, key: string}[]} chords
 */
function typeChords(self, out, chords) {
	const allCtrl = chords.every((chord) => chord.ctrl);
	let keptCtrl = false;
	const lifted = [];
	for (const key of heldModifierKeys(self, out)) {
		if (allCtrl && self.names.modifierRole(key) === 'ctrl') keptCtrl = true;
		else lifted.push(key);
	}
	for (const key of lifted) out.push({ type: UP, key, handoff: 'suspended' });
	for (const chord of chords) {
		const pressCtrl = chord.ctrl && !keptCtrl;
		if (pressCtrl) out.push({ type: DOWN, key: 'left_ctrl' });
		if (chord.shift) out.push({ type: DOWN, key: 'left_shift' });
		tapKey(self, out, chord.key);
		if (chord.shift) out.push({ type: UP, key: 'left_shift' });
		if (pressCtrl) out.push({ type: UP, key: 'left_ctrl' });
	}
	for (let index = lifted.length - 1; index >= 0; index--) {
		out.push({ type: DOWN, key: lifted[index], handoff: 'restored' });
	}
}

/**
 * Whether RCtrl, tapping the one-shot Shift, is physically down.
 * @param {TapHoldEngine} self
 * @returns {boolean}
 */
export function rctrlOneShotDown(self) {
	const config = self.byKey.get('right_ctrl');
	return (
		self.physicalDown.has('right_ctrl') && config !== undefined && config.tap === 'one_shot_shift'
	);
}

/** @param {TapHoldEngine} self */
function laltTabChords(self) {
	return rctrlOneShotDown(self) ? [{ ctrl: false, shift: true, key: 'tab' }] : null;
}

/**
 * What LAlt's Backspace tap types under the keys held (lalt.ahk 4.10).
 * @param {TapHoldEngine} self
 */
function laltBackspaceChords(self) {
	const down = self.physicalDown;
	const lctrl = down.has('left_ctrl');
	const rctrl = down.has('right_ctrl');
	const shift = down.has('left_shift') || down.has('right_shift');
	const config = self.byKey.get('right_ctrl');
	const rctrlOneShot = config !== undefined && config.tap === 'one_shot_shift';
	const rctrlCtrl = rctrl && !rctrlOneShot;
	if ((lctrl || rctrlCtrl) && shift) return [{ ctrl: true, key: 'delete' }];
	if (rctrl && rctrlOneShot) {
		return [
			{ ctrl: lctrl, key: ARROW_RIGHT },
			{ ctrl: lctrl, key: 'backspace' }
		];
	}
	if (shift) return [{ ctrl: false, key: 'delete' }];
	if (lctrl || rctrlCtrl) return [{ ctrl: true, key: 'backspace' }];
	return null;
}

/**
 * What RCtrl's Backspace tap types under the keys held (rctrl.ahk 7.1).
 * @param {TapHoldEngine} self
 */
function rctrlBackspaceChords(self) {
	const down = self.physicalDown;
	if (down.has('left_shift')) return [{ ctrl: false, key: 'delete' }];
	const config = self.byKey.get('left_alt');
	if (down.has('left_alt') && config !== undefined && config.tap === 'one_shot_shift') {
		return [
			{ ctrl: false, key: ARROW_RIGHT },
			{ ctrl: false, key: 'backspace' }
		];
	}
	return null;
}

const KEY_TAP_CHORDS = Object.freeze({
	backspace: { left_alt: laltBackspaceChords, right_ctrl: rctrlBackspaceChords },
	tab: { left_alt: laltTabChords }
});

// ============================
// ======= 3/ Tap =============
// ============================

/**
 * Types a key tap, or what the key's Windows logic types in its place.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {string} typed
 * @param {number} now
 */
function typeKeyTap(self, out, config, typed, now) {
	const logic = KEY_TAP_CHORDS[typed] && KEY_TAP_CHORDS[typed][config.id];
	const chords = logic ? logic(self) : null;
	if (!chords) {
		typeTap(self, out, typed, now);
		return;
	}
	self.oneShotUntil = null;
	typeChords(self, out, chords);
}

/**
 * The tap a key runs now: an unarmed catalogue action is no tap action.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @returns {string}
 */
function effectiveTap(self, config) {
	const tap = config.tap;
	if (tap === '' || tap === 'none' || tap === 'one_shot_shift' || KEY_TAPS[tap]) return tap;
	if (self.tapBlocked !== null && self.tapBlocked(tap) === true) return '';
	return tap;
}

/**
 * Runs a tap: a key, the one-shot arm or a catalogue action.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {string} key The key itself, typed by an empty tap.
 * @param {number} now
 */
export function runTap(self, out, config, key, now) {
	const tap = effectiveTap(self, config);
	if (tap === 'none') return;
	if (tap === 'one_shot_shift') {
		armOneShot(self, out, now);
		return;
	}
	const typed = tap === '' ? key : KEY_TAPS[tap];
	if (typed) typeKeyTap(self, out, config, typed, now);
	else out.push({ type: 'action', action: tap, binding: 'tap_hold__' + config.id });
}
