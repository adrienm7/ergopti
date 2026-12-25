// packages/features/tap-hold/src/web/engine.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Decision Engine (web)
 * DESCRIPTION:
 * The browser port of the Linux driver's tap-hold engine
 * (tap_hold/engine/engine.lua), which follows the Windows
 * hotkeys: fed the physical presses and releases of a keyboard with their
 * time, and the time through tick(), it returns what applications would
 * receive: key presses and releases (the holds' modifiers among them), the
 * catalogue actions a tap runs, layer entries and exits, and the arm of the
 * one-shot Shift.
 *
 * FEATURES & RATIONALE:
 * 1. The same decision as the drivers: the hold is taken at key-down, so a
 *    chord under it never waits. A release is a tap only within the key's
 *    threshold, no sooner than the shared tap minimum, with no other key
 *    pressed, repeated or released and no click in between.
 * 2. A typing key of [tap_hold.rollover] that keeps its own key on a tap and
 *    has a hold is decided by the order of the releases: a tap when it comes
 *    up first or a second key is struck, its hold when the key struck under it
 *    comes up first or its threshold passes; the keys struck meanwhile wait
 *    and are replayed in order (memory entry
 *    project-a-typing-key-is-decided-by-the-order-of-the-releases).
 * 3. A modifier hold pressed alone still taps up to lone_tap_max_ms
 *    (_shared/tap_hold/engine/lone_tap.lua); the one-shot Shift spends itself
 *    as one_shot_shift_core.lua decides and expires after its timeout
 *    (one_shot_timeout.lua, 0 = no limit).
 * 4. A tap-hold key pressed while another key holds the layer is the layer's
 *    key when the layer maps it, LAlt tapping Backspace is swallowed, any
 *    other key is itself (project-layer-key-under-another-holder).
 * 5. The thumb Backspace and Tab taps type what Windows' BackSpaceLogic types
 *    under the keys held (thumb_backspace_vectors.json).
 * 6. Pure and single-source: the clock is each event's `at`, the timings and
 *    the catalogue come from the generated shared data, what a key types in
 *    the visitor's layout is the caller's callback. No DOM, no Date.now().
 * 7. This module holds the state and the public API; bindings.js compiles the
 *    keys, events.js decides, one_shot.js and taps.js type, output.js sends.
 * 8. Out of scope here, kept by the Linux engine only: several physical
 *    keyboards sharing one key (receipt scopes), the hook's custody journal,
 *    sticky_* modifiers armed by catalogue actions, the navigation layer's
 *    chords and repeat counts (the caller's layer module runs them on a
 *    `layer_key` event).
 * ==============================================================================
 */

import { compileBindings, optionalFunction, requireMs } from './bindings.js';
import { holdModifiers, processKey, resolveRoll } from './events.js';
import { createKeyNames } from './keys.js';
import { titleCase } from './one_shot.js';
import { DOWN, REPEAT, UP, cancelTaps } from './output.js';

// ============================
// ======= 1/ Types ===========
// ============================

/**
 * @typedef {object} Binding
 * @property {string} [tap] What a tap does: a key of KEY_TAPS, one_shot_shift,
 *   none, or a catalogue action id; absent, the key types itself.
 * @property {string} [hold] Hold-picker modifiers joined by "+" (ctrl+shift).
 * @property {string} [hold_layer] A hold-picker layer (nav).
 * @property {number} threshold_ms The tap-versus-hold threshold.
 * @property {boolean} [enabled] False leaves the key alone.
 */

/**
 * @typedef {object} PlanStep
 * @property {string} key The engine key the step strikes.
 * @property {string[]} mods Level modifiers of the step (shift, altgr).
 */

/**
 * @typedef {object} EngineOptions
 * @property {import('../../_generated/web/tap_hold_data.js').TapHoldData} defaults The generated TAP_HOLD_DATA.
 * @property {Record<string, Binding>} bindings Catalogue id -> binding.
 * @property {number} [loneTapMaxMs] tap_holds.lone_modifier_tap_max_ms; absent, the shared default.
 * @property {number} [oneShotTimeoutMs] tap_holds.sticky_timeout_ms; absent, the shared default.
 * @property {(key: string) => (string|null)} [keyText] The text a key types now in the visitor's layout.
 * @property {(text: string) => (PlanStep[]|null)} [planText] The strokes the layout types a text with.
 * @property {(char: string) => (string|null)} [oneShotResult] See createOneShotResult.
 * @property {(text: string) => string} [titleCase] Title case of a key's text; absent, titleCase().
 * @property {() => boolean} [capsLocked] Whether Caps Lock is locked; absent, never.
 * @property {(layer: string, key: string) => boolean} [layerMaps] Whether a held layer maps a key.
 * @property {(action: string) => boolean} [tapBlocked] Whether a catalogue action is unarmed now.
 */

/**
 * @typedef {object} EngineEvent
 * @property {'down'|'up'|'repeat'|'action'|'text'|'layer'|'layer_key'|'mask'|'one_shot_shift'} type
 * @property {string} [key] The key of a down, up, repeat or layer_key event.
 * @property {'suspended'|'restored'} [handoff] A key lifted around a tap and pressed back.
 * @property {string} [action] The catalogue action a tap runs.
 * @property {string} [binding] The action's source, tap_hold__<key>.
 * @property {string} [text] Text the layout cannot type, for the caller to insert.
 * @property {string} [layer] The layer of a layer or layer_key event.
 * @property {boolean} [active] Whether the layer is now on.
 * @property {'down'|'up'|'repeat'} [edge] The edge of a layer_key event.
 * @property {number} [until] The deadline of a one-shot arm (Infinity: none).
 */

// ===============================
// ======= 2/ Construction =======
// ===============================

/**
 * Creates a tap-hold engine for one configuration.
 * @param {EngineOptions} options The configuration.
 * @returns {TapHoldEngine} The engine.
 */
export function createTapHoldEngine(options) {
	if (!options || typeof options !== 'object')
		throw new TypeError('createTapHoldEngine needs options');
	return new TapHoldEngine(options);
}

/**
 * The engine state and its public methods; build it with createTapHoldEngine.
 */
export class TapHoldEngine {
	/**
	 * @param {EngineOptions} options The configuration.
	 */
	constructor(options) {
		const defaults = options.defaults;
		if (!defaults || !defaults.timings || !defaults.hold_picker) {
			throw new TypeError('options.defaults must be the generated TAP_HOLD_DATA');
		}
		/** @private */
		this.names = createKeyNames(defaults);
		const timings = defaults.timings;
		const lone = defaults.lone_modifier_tap_max_ms;
		const oneShotBounds = defaults.one_shot_timeout_bounds;
		/** @private */
		this.tapMinMs = timings.tap_min_ms;
		/** @private */
		this.loneTapMaxMs = requireMs(
			'loneTapMaxMs',
			options.loneTapMaxMs === undefined ? lone.default : options.loneTapMaxMs,
			lone.min,
			lone.max
		);
		/** @private */
		this.oneShotTimeoutMs = requireMs(
			'oneShotTimeoutMs',
			options.oneShotTimeoutMs === undefined
				? timings.one_shot_timeout_ms
				: options.oneShotTimeoutMs,
			oneShotBounds.min,
			oneShotBounds.max
		);
		/** @private */
		this.keyText = optionalFunction('keyText', options.keyText);
		/** @private */
		this.planText = optionalFunction('planText', options.planText);
		/** @private */
		this.oneShotResult = optionalFunction('oneShotResult', options.oneShotResult);
		/** @private */
		this.titleCase = optionalFunction('titleCase', options.titleCase) || titleCase;
		/** @private */
		this.capsLocked = optionalFunction('capsLocked', options.capsLocked);
		/** @private */
		this.layerMaps = optionalFunction('layerMaps', options.layerMaps);
		/** @private */
		this.tapBlocked = optionalFunction('tapBlocked', options.tapBlocked);
		/** @private */
		this.lastAt = -Infinity;
		this.reset();
		/** @private */
		this.byKey = compileBindings(
			options.bindings,
			defaults,
			this.names.catalogIds,
			Boolean(this.keyText && this.planText && this.oneShotResult)
		);
	}

	/**
	 * Forgets every runtime state (release_all's bookkeeping).
	 */
	reset() {
		/** @private key -> { downAt, cancelled, emitted, layer, tapped, ... } */
		this.held = new Map();
		/** @private */
		this.layerDepth = 0;
		/** @private */
		this.layerName = null;
		/** @private key -> layer it was pressed on */
		this.layerKeys = new Map();
		/** @private */
		this.oneShotUntil = null;
		/** @private key -> 'shift' | 'spent' | 'rolled' */
		this.oneShotKeys = new Map();
		/** @private */
		this.oneShotSwallowed = new Set();
		/** @private */
		this.nativeKeys = new Set();
		/** @private */
		this.instantDown = new Set();
		/** @private */
		this.keyRefs = new Map();
		/** @private */
		this.keyOrder = [];
		/** @private */
		this.passedDown = new Set();
		/** @private */
		this.modifiersDown = new Set();
		/** @private */
		this.physicalDown = new Set();
		/** @private */
		this.undecided = null;
	}

	// ============================
	// ======= 3/ Public API ======
	// ============================

	/**
	 * Whether the engine handles a key (a bound catalogue key).
	 * @param {string} key Engine key name.
	 * @returns {boolean}
	 */
	handles(key) {
		return this.byKey.has(key);
	}

	/**
	 * Processes one physical key event.
	 * @param {{type: 'down'|'up'|'repeat', key: string, at: number}} event
	 * @returns {EngineEvent[]} What applications receive, in order.
	 */
	process(event) {
		if (!event || (event.type !== DOWN && event.type !== UP && event.type !== REPEAT)) {
			throw new TypeError('an event is { type: down|up|repeat, key, at }');
		}
		if (typeof event.key !== 'string' || event.key === '')
			throw new TypeError('an event names its key');
		this.clock(event.at);
		return processKey(this, event.key, event.type, event.at);
	}

	/**
	 * Lets time pass: an undecided typing key past its threshold becomes its
	 * hold, and a hold that waits for its threshold (RCtrl's one-shot Shift)
	 * goes down. Call it before each event, at that event's time, and from a
	 * timer.
	 * @param {number} at The clock of the events.
	 * @returns {EngineEvent[]} What to dispatch.
	 */
	tick(at) {
		this.clock(at);
		const out = [];
		const pending = this.undecided;
		if (
			pending !== null &&
			at - this.held.get(pending).downAt > this.byKey.get(pending).thresholdMs
		) {
			for (const event of resolveRoll(this, pending, 'hold', at, false)) out.push(event);
		}
		for (const [key, state] of this.held) {
			const config = this.byKey.get(key);
			if (state.holdPending && at - state.downAt > config.thresholdMs) {
				state.holdPending = false;
				holdModifiers(this, out, config, state);
			}
		}
		return out;
	}

	/**
	 * A click, its release or a wheel turn: every held tap-hold key is a chord.
	 */
	activity() {
		cancelTaps(this, null, true);
	}

	/**
	 * Releases everything this engine holds down and forgets its state.
	 * @returns {EngineEvent[]} Key-ups in the reverse order they went down, then the layer's exit.
	 */
	releaseAll() {
		const out = [];
		for (let index = this.keyOrder.length - 1; index >= 0; index--) {
			const key = this.keyOrder[index];
			if (!this.passedDown.has(key)) out.push({ type: UP, key });
		}
		for (const [key, layer] of this.layerKeys)
			out.push({ type: 'layer_key', layer, key, edge: UP });
		if (this.layerDepth > 0) out.push({ type: 'layer', layer: this.layerName, active: false });
		this.reset();
		return out;
	}

	/**
	 * A read-only view of the state a page draws.
	 * @param {number} at The clock now.
	 * @returns {{layer: string|null, oneShotArmed: boolean, undecided: string|null, held: string[], down: string[]}}
	 */
	snapshot(at) {
		return {
			layer: this.layerDepth > 0 ? this.layerName : null,
			oneShotArmed: this.oneShotUntil !== null && at <= this.oneShotUntil,
			undecided: this.undecided,
			held: [...this.held.keys()],
			down: this.keyOrder.slice()
		};
	}

	/**
	 * Refuses a clock that is not a number or goes back in time.
	 * @param {unknown} at Candidate clock.
	 */
	clock(at) {
		if (typeof at !== 'number' || !Number.isFinite(at))
			throw new TypeError('at must be a finite number of ms');
		if (at < this.lastAt) throw new RangeError(`the clock went back from ${this.lastAt} to ${at}`);
		this.lastAt = at;
	}
}
