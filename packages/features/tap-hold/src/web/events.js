// packages/features/tap-hold/src/web/events.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Decisions (web)
 * DESCRIPTION:
 * Decides each key event of the browser tap-hold engine (the Linux engine's
 * local process()): a bound key's tap or hold, a typing key's rollover, and
 * what any other key does under a hold, a layer or an armed one-shot Shift.
 *
 * FEATURES & RATIONALE:
 * 1. The hold is taken at key-down, so a chord under it never waits; a roll
 *    key alone waits, for the order of the releases.
 * 2. The keys struck while a roll key is undecided are replayed through the
 *    same entry (processKey), so rollover and events live in one module.
 * ==============================================================================
 */

import { spendOneShotShift, takeOneShot, typeText } from './one_shot.js';
import {
	DOWN,
	REPEAT,
	UP,
	cancelTaps,
	enterLayer,
	isModifier,
	layerMaps,
	leaveLayer,
	maskLoneRelease,
	modifierHeld,
	pass,
	press,
	pressLayerKey,
	release
} from './output.js';
import { rctrlOneShotDown, runTap } from './taps.js';

/** @typedef {import('./engine.js').TapHoldEngine} TapHoldEngine */
/** @typedef {import('./engine.js').EngineEvent} EngineEvent */

// ============================
// ======= 1/ Rules ===========
// ============================

// The keys that are themselves under a held modifier (Ctrl+Tab, Shift+Tab),
// as the Windows hotkeys without a wildcard are.
const NATIVE_UNDER_MODIFIER = new Set([
	'escape',
	'backspace',
	'tab',
	'enter',
	'space',
	'delete',
	'context_menu'
]);

/**
 * The longest press that still types the tap (lone_tap.lua tap_max_ms).
 * @param {number} thresholdMs The key's threshold.
 * @param {boolean} loneModifier Whether the key is a modifier pressed alone.
 * @param {number} windowMs The lone tap window, 0 strict.
 * @returns {number} Milliseconds.
 */
export function tapMaxMs(thresholdMs, loneModifier, windowMs) {
	return loneModifier && windowMs > thresholdMs ? windowMs : thresholdMs;
}

// ============================
// ======= 2/ Hold ============
// ============================

/**
 * Presses a hold's modifiers.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {object} state
 */
export function holdModifiers(self, out, config, state) {
	for (const mod of config.mods) {
		press(self, out, mod);
		state.emitted.push(mod);
	}
}

/**
 * Enters a hold's layer, when it has one.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {object} state
 */
function holdLayer(self, out, config, state) {
	if (!config.layer) return;
	state.layer = true;
	enterLayer(self, out, config.layer);
}

// ============================
// ======= 3/ Rollover ========
// ============================

/**
 * Decides an undecided roll key and replays the keys struck meanwhile.
 * @param {TapHoldEngine} self
 * @param {string} key The roll key.
 * @param {'tap'|'hold'} decision
 * @param {number} now
 * @param {boolean} released Whether the roll key itself came up.
 * @returns {EngineEvent[]}
 */
export function resolveRoll(self, key, decision, now, released) {
	const config = self.byKey.get(key);
	const state = self.held.get(key);
	const out = [];
	const queue = state.queue;
	state.undecided = false;
	state.queue = null;
	self.undecided = null;
	if (released) self.held.delete(key);
	if (decision === 'hold') {
		holdModifiers(self, out, config, state);
		holdLayer(self, out, config, state);
		if (queue.length > 0) state.cancelled = true;
	} else {
		state.tapped = true;
		if (!state.cancelled) runTap(self, out, config, key, now);
	}
	for (const queued of queue)
		for (const event of processKey(self, queued.key, DOWN, queued.at)) out.push(event);
	return out;
}

/**
 * Another key's event while a roll key is undecided.
 * @param {TapHoldEngine} self
 * @param {string} pending
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @returns {EngineEvent[]|null} Null for a key that was down before the roll key.
 */
function rollOtherKey(self, pending, key, edge, now) {
	const state = self.held.get(pending);
	if (edge === DOWN) {
		state.queue.push({ key, at: now });
		if (state.queue.length >= 2) return resolveRoll(self, pending, 'tap', now, false);
		return [];
	}
	if (!state.queue.some((queued) => queued.key === key)) return null;
	if (edge === REPEAT) return [];
	const out = resolveRoll(self, pending, 'hold', now, false);
	for (const event of processKey(self, key, UP, now)) out.push(event);
	return out;
}

/**
 * Swallows a key's press, its repeats and its release.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function swallowUntilRelease(self, key, now) {
	self.held.set(key, { downAt: now, cancelled: true, emitted: [], tapped: true });
	return [];
}

// =============================
// ======= 4/ Bound keys =======
// =============================

/**
 * Leaves a key to itself until its release.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {EngineEvent[]}
 */
function pressNative(self, key) {
	self.nativeKeys.add(key);
	return pass(self, key, DOWN);
}

/**
 * Runs a key's tap at its press: it holds nothing until its release.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function pressInstant(self, out, config, key, now) {
	cancelTaps(self, null);
	self.instantDown.add(key);
	runTap(self, out, config, key, now);
	return out;
}

/**
 * A bound key pressed while another key holds the layer: swallowed, the
 * layer's key, or itself.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function pressUnderLayer(self, config, key, now) {
	cancelTaps(self, null);
	if (config.swallowedOnLayer) return swallowUntilRelease(self, key, now);
	if (layerMaps(self, key)) return pressLayerKey(self, key);
	return pressNative(self, key);
}

/**
 * Whether a press is LAlt's Tab under RCtrl tapping the one-shot Shift, which
 * is Shift+Tab.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @returns {boolean}
 */
function isShiftTab(self, config) {
	return (
		config.id === 'left_alt' &&
		config.tap === 'tab' &&
		!config.holdsModifier &&
		rctrlOneShotDown(self)
	);
}

/**
 * Starts a typing key whose tap or hold the order of the releases decides.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {number} now
 */
function startRoll(self, key, now) {
	self.held.set(key, { downAt: now, cancelled: false, emitted: [], undecided: true, queue: [] });
	self.undecided = key;
}

/**
 * Takes a key's hold at its press.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} config
 * @param {string} key
 * @param {number} now
 */
function takeHold(self, out, config, key, now) {
	const state = {
		downAt: now,
		cancelled: false,
		emitted: [],
		layer: false,
		tapped: false,
		tapBlocked: config.tapNeedsUp.some((needed) => self.physicalDown.has(needed))
	};
	self.held.set(key, state);
	holdLayer(self, out, config, state);
	if (config.holdPastThreshold) {
		state.holdPending = true;
		return;
	}
	holdModifiers(self, out, config, state);
	if (config.tapAtDown) {
		state.tapped = true;
		runTap(self, out, config, key, now);
	}
}

/**
 * The press of a bound tap-hold key.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function pressBound(self, config, key, now) {
	const out = [];
	if (self.held.has(key)) return out;
	if (self.layerName !== null) return pressUnderLayer(self, config, key, now);
	if (isShiftTab(self, config)) return pressInstant(self, out, config, key, now);
	if ((NATIVE_UNDER_MODIFIER.has(key) || config.nativeUnderModifier) && modifierHeld(self)) {
		cancelTaps(self, null);
		return pressNative(self, key);
	}
	if (config.skipWhileDown.some((blocker) => self.physicalDown.has(blocker))) {
		cancelTaps(self, key);
		return swallowUntilRelease(self, key, now);
	}
	spendOneShotShift(self, out);
	if (config.instant) return pressInstant(self, out, config, key, now);
	cancelTaps(self, key);
	if (config.roll) startRoll(self, key, now);
	else takeHold(self, out, config, key, now);
	return out;
}

/**
 * Whether a hold released now was a tap.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {object} state
 * @param {number} now
 * @returns {boolean}
 */
function wasTap(self, config, state, now) {
	const elapsed = now - state.downAt;
	return (
		!state.cancelled &&
		!state.tapBlocked &&
		elapsed <= tapMaxMs(config.thresholdMs, config.loneModifier, self.loneTapMaxMs) &&
		elapsed >= self.tapMinMs &&
		!config.tapNeedsUpAtRelease.some((needed) => self.physicalDown.has(needed))
	);
}

/**
 * The release of a bound tap-hold key.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function releaseBound(self, config, key, now) {
	const state = self.held.get(key);
	if (!state) return [{ type: UP, key }];
	if (state.undecided) return resolveRoll(self, key, 'tap', now, true);
	const out = [];
	self.held.delete(key);
	maskLoneRelease(self, out, state);
	for (let index = state.emitted.length - 1; index >= 0; index--)
		release(self, out, state.emitted[index]);
	if (state.layer) leaveLayer(self, out);
	if (!state.tapped && wasTap(self, config, state, now)) runTap(self, out, config, key, now);
	return out;
}

/**
 * One event of a bound tap-hold key.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function processBound(self, config, key, edge, now) {
	if (self.instantDown.has(key)) {
		const out = [];
		if (edge === UP) self.instantDown.delete(key);
		if (edge === REPEAT) runTap(self, out, config, key, now);
		return out;
	}
	if (edge === REPEAT) return [];
	return edge === DOWN ? pressBound(self, config, key, now) : releaseBound(self, config, key, now);
}

// =============================
// ======= 5/ Other keys =======
// =============================

/**
 * An event of a key the held layer took at its press, whatever is held now.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @returns {EngineEvent[]}
 */
function processLayerKey(self, key, edge) {
	const layer = self.layerKeys.get(key);
	if (edge === DOWN) return [];
	if (edge === UP) self.layerKeys.delete(key);
	return [{ type: 'layer_key', layer, key, edge: /** @type {'up'|'repeat'} */ (edge) }];
}

/**
 * The press of a key with no binding, through an armed one-shot Shift.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function pressOther(self, key, now) {
	const out = [];
	const rolled = !isModifier(self, key) && spendOneShotShift(self, out);
	const [verdict, text] = takeOneShot(self, key, now);
	if (verdict === 'text') {
		self.oneShotSwallowed.add(key);
		typeText(self, out, /** @type {string} */ (text));
		return out;
	}
	if (verdict === null && !rolled) return pass(self, key, DOWN);
	self.oneShotKeys.set(key, verdict === 'shift' ? 'shift' : 'rolled');
	if (verdict === 'shift') press(self, out, 'left_shift');
	press(self, out, key);
	return out;
}

/**
 * A repeat or the release of a key the one-shot Shift wraps.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @returns {EngineEvent[]}
 */
function processWrapped(self, key, edge) {
	if (edge === REPEAT) return [{ type: REPEAT, key }];
	const out = [];
	const wrapped = self.oneShotKeys.get(key);
	self.oneShotKeys.delete(key);
	release(self, out, key);
	if (wrapped === 'shift') release(self, out, 'left_shift');
	return out;
}

/**
 * One event of a key with no binding: a chord for every held tap-hold key.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function processOther(self, key, edge, now) {
	if (self.oneShotSwallowed.has(key)) {
		if (edge === UP) self.oneShotSwallowed.delete(key);
		return [];
	}
	const wrapped = self.oneShotKeys.has(key);
	if (edge === DOWN) {
		cancelTaps(self, null);
		if (layerMaps(self, key)) return pressLayerKey(self, key);
		return wrapped ? pass(self, key, edge) : pressOther(self, key, now);
	}
	return wrapped ? processWrapped(self, key, edge) : pass(self, key, edge);
}

// ============================
// ======= 6/ Events ==========
// ============================

/**
 * Processes one key event (the Linux engine's local process()).
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @returns {EngineEvent[]}
 */
export function processKey(self, key, edge, now) {
	if (edge === DOWN) self.physicalDown.add(key);
	else if (edge === UP) self.physicalDown.delete(key);

	if (self.undecided !== null && key !== self.undecided) {
		const handled = rollOtherKey(self, self.undecided, key, edge, now);
		if (handled !== null) return handled;
	}

	// A release or a repeat is activity too (Windows' A_PriorKey).
	if (edge !== DOWN) cancelTaps(self, key);

	if (self.layerKeys.has(key)) return processLayerKey(self, key, edge);
	if (self.nativeKeys.has(key)) {
		if (edge === UP) self.nativeKeys.delete(key);
		return pass(self, key, edge);
	}
	const config = self.byKey.get(key);
	return config ? processBound(self, config, key, edge, now) : processOther(self, key, edge, now);
}
