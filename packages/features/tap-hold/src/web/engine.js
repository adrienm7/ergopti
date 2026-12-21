// packages/features/tap-hold/src/web/engine.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Decision Engine (web)
 * DESCRIPTION:
 * The browser port of the Linux tap-hold engine
 * (apps/ergoptia/linux/tap_hold/engine/engine.lua), which follows the Windows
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
 * 7. Out of scope here, kept by the Linux engine only: several physical
 *    keyboards sharing one key (receipt scopes), the hook's custody journal,
 *    sticky_* modifiers armed by catalogue actions, the navigation layer's
 *    chords and repeat counts (the caller's layer module runs them on a
 *    `layer_key` event).
 * ==============================================================================
 */

import { createKeyNames } from './keys.js';

// ============================
// ======= 1/ Rules ===========
// ============================

const DOWN = 'down';
const UP = 'up';
const REPEAT = 'repeat';

// The key a hold-picker modifier holds: its left side (Linux MODIFIER_CODES).
const HOLD_KEY_OF_MODIFIER = Object.freeze({
	ctrl: 'left_ctrl',
	shift: 'left_shift',
	alt: 'left_alt',
	alt_gr: 'alt_gr',
	win: 'win'
});

// The keys whose plain ctrl / shift hold is their own side, as on Windows.
const OWN_SIDE_MODIFIER = Object.freeze({
	right_ctrl: Object.freeze({ ctrl: 'right_ctrl' }),
	right_shift: Object.freeze({ shift: 'right_shift' })
});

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

// What a key with a tap and no hold does while it is down, as its Windows
// tap-only hotkey does (see the Linux engine's NO_HOLD_BY_KEY for the AHK
// sources of each row).
const NO_HOLD_BY_KEY = Object.freeze({
	left_shift: { own: true },
	left_ctrl: { own: true },
	right_shift: { own: true },
	alt_gr: { own: true }
});
const NO_HOLD_BY_TAP = Object.freeze({
	tab: { alt_tab_monitor: { mods: ['left_alt'], strictTap: true } },
	left_alt: {
		alt_tab_monitor: { mods: ['left_alt'], strictTap: true },
		one_shot_shift: {
			mods: ['left_shift'],
			tapAtDown: true,
			nativeUnderModifier: true,
			skipWhileDown: ['right_ctrl', 'caps_lock', 'left_shift', 'left_ctrl']
		}
	},
	right_ctrl: {
		tab: { own: true, strictTap: true },
		one_shot_shift: { mods: ['left_shift'], holdPastThreshold: true }
	}
});

// LCtrl taps only with CapsLock and LAlt up at its press (lshift_lctrl.ahk 3.1).
const TAP_NEEDS_UP = Object.freeze({ left_ctrl: ['caps_lock', 'left_alt'] });
// LAlt tapping Backspace with a layer hold taps only with CapsLock up at its
// release (lalt.ahk 4.5).
const LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE = Object.freeze({ left_alt: ['caps_lock'] });
// The keys the layer swallows while another key holds it (nav_layer.ahk).
const SWALLOWED_ON_LAYER = Object.freeze({ left_alt: { tap: 'backspace', layer: 'nav' } });

// Tap actions that are a single key, typed through the engine like the key.
const KEY_TAPS = Object.freeze({
	enter: 'enter',
	tab: 'tab',
	backspace: 'backspace',
	escape: 'escape',
	delete: 'delete',
	space: 'space',
	caps_lock: 'caps_lock'
});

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

// Modifiers whose lone release opens a menu bar or a launcher: Alt, AltGr
// (plain Alt on some layouts) and Super.
const MENU_MODIFIERS = new Set(['left_alt', 'alt_gr', 'win', 'MetaRight']);
// The level keys the engine counts as held (Shift and AltGr).
const LEVEL_KEYS = Object.freeze(['left_shift', 'right_shift', 'alt_gr']);
// The usual shortcut modifier keys.
const SHORTCUT_KEYS = Object.freeze(['left_ctrl', 'right_ctrl', 'left_alt', 'win', 'MetaRight']);
// The key a planned step presses for its level.
const LEVEL_MODIFIER_KEY = Object.freeze({ shift: 'left_shift', altgr: 'alt_gr' });

const ARROW_RIGHT = 'ArrowRight';

// ============================
// ======= 2/ Validation ======
// ============================

/**
 * Requires a whole number of milliseconds within bounds.
 * @param {string} name Option name.
 * @param {unknown} value Candidate.
 * @param {number} min Lower bound.
 * @param {number} max Upper bound.
 * @returns {number} The value.
 */
function requireMs(name, value, min, max) {
	if (!Number.isInteger(value) || value < min || value > max) {
		throw new RangeError(
			`${name} must be a whole number of ms from ${min} to ${max}, got ${String(value)}`
		);
	}
	return /** @type {number} */ (value);
}

/**
 * Requires a function or nothing.
 * @param {string} name Option name.
 * @param {unknown} value Candidate.
 * @returns {Function|null} The function.
 */
function optionalFunction(name, value) {
	if (value === undefined || value === null) return null;
	if (typeof value !== 'function') throw new TypeError(`${name} must be a function`);
	return value;
}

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
 * @param {Readonly<Record<string, any>>} defaults The generated TAP_HOLD_DATA.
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
// ======= 3/ Construction ====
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
 * @property {Readonly<Record<string, any>>} defaults The generated TAP_HOLD_DATA.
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
		this.names = createKeyNames(defaults);
		const timings = defaults.timings;
		const lone = defaults.lone_modifier_tap_max_ms;
		const oneShotBounds = defaults.one_shot_timeout_bounds;
		this.tapMinMs = timings.tap_min_ms;
		this.loneTapMaxMs = requireMs(
			'loneTapMaxMs',
			options.loneTapMaxMs === undefined ? lone.default : options.loneTapMaxMs,
			lone.min,
			lone.max
		);
		this.oneShotTimeoutMs = requireMs(
			'oneShotTimeoutMs',
			options.oneShotTimeoutMs === undefined
				? timings.one_shot_timeout_ms
				: options.oneShotTimeoutMs,
			oneShotBounds.min,
			oneShotBounds.max
		);
		this.keyText = optionalFunction('keyText', options.keyText);
		this.planText = optionalFunction('planText', options.planText);
		this.oneShotResult = optionalFunction('oneShotResult', options.oneShotResult);
		this.titleCase = optionalFunction('titleCase', options.titleCase) || titleCase;
		this.capsLocked = optionalFunction('capsLocked', options.capsLocked);
		this.layerMaps = optionalFunction('layerMaps', options.layerMaps);
		this.tapBlocked = optionalFunction('tapBlocked', options.tapBlocked);
		this.lastAt = -Infinity;
		this.byKey = new Map();
		this.reset();
		this.configure(options.bindings, defaults);
	}

	/**
	 * Forgets every runtime state (release_all's bookkeeping).
	 */
	reset() {
		this.held = new Map(); // key -> { downAt, cancelled, emitted, layer, tapped, ... }
		this.layerDepth = 0;
		this.layerName = null;
		this.layerKeys = new Map(); // key -> layer it was pressed on
		this.oneShotUntil = null;
		this.oneShotKeys = new Map(); // key -> 'shift' | 'spent' | 'rolled'
		this.oneShotSwallowed = new Set();
		this.nativeKeys = new Set();
		this.instantDown = new Set();
		this.keyRefs = new Map();
		this.keyOrder = [];
		this.passedDown = new Set();
		this.modifiersDown = new Set();
		this.physicalDown = new Set();
		this.undecided = null;
	}

	/**
	 * Compiles the bindings as the Linux engine's M.new does.
	 * @param {Record<string, Binding>} bindings Catalogue id -> binding.
	 * @param {Readonly<Record<string, any>>} defaults The generated data.
	 */
	configure(bindings, defaults) {
		if (!bindings || typeof bindings !== 'object')
			throw new TypeError('options.bindings must be an object');
		const rollKeys = new Set(defaults.rollover_keys);
		const picker = defaults.hold_picker;
		const maxMs = defaults.timings.max_activation_ms;
		for (const [id, binding] of Object.entries(bindings)) {
			if (!this.names.catalogIds.has(id))
				throw new RangeError(`'${id}' is no tap-hold catalogue key`);
			if (!binding || typeof binding !== 'object')
				throw new TypeError(`binding '${id}' must be an object`);
			if (binding.enabled === false) continue;
			const thresholdMs = requireMs(`${id}.threshold_ms`, binding.threshold_ms, 1, maxMs);
			let mods = [];
			if (binding.hold !== undefined) {
				if (typeof binding.hold !== 'string' || binding.hold === '') {
					throw new TypeError(`binding '${id}': hold must be a non-empty string`);
				}
				for (const part of binding.hold.split('+')) {
					if (!picker.modifiers.includes(part)) {
						throw new RangeError(`binding '${id}': '${part}' is not a hold-picker modifier`);
					}
					const own = OWN_SIDE_MODIFIER[id];
					mods.push(own && own[part] ? own[part] : HOLD_KEY_OF_MODIFIER[part]);
				}
			}
			let layer = null;
			if (binding.hold_layer !== undefined) {
				if (!picker.layers.includes(binding.hold_layer)) {
					throw new RangeError(
						`binding '${id}': '${binding.hold_layer}' is not a hold-picker layer`
					);
				}
				if (mods.length > 0)
					throw new RangeError(`binding '${id}' holds both a modifier and a layer`);
				layer = binding.hold_layer;
			}
			if (binding.tap !== undefined && (typeof binding.tap !== 'string' || binding.tap === '')) {
				throw new TypeError(`binding '${id}': tap must be a non-empty string`);
			}
			const tap = binding.tap === undefined ? '' : binding.tap;
			if (tap === 'one_shot_shift' && (!this.keyText || !this.planText || !this.oneShotResult)) {
				throw new TypeError(
					"a one-shot Shift needs keyText, planText and oneShotResult: what a key types is the layout's to say"
				);
			}
			const swallowed = SWALLOWED_ON_LAYER[id];
			const swallowedOnLayer =
				swallowed !== undefined && tap === swallowed.tap && layer === swallowed.layer;
			const noHold = mods.length === 0 && layer === null;
			// A native tap and no hold is the key itself: left alone.
			if (tap === '' && noHold) continue;
			const rule = noHold ? (NO_HOLD_BY_TAP[id] || {})[tap] || NO_HOLD_BY_KEY[id] || null : null;
			if (rule) {
				mods = rule.own ? [id] : rule.mods || [];
				layer = null;
			}
			const config = {
				id,
				tap,
				mods: layer ? [] : mods,
				layer,
				swallowedOnLayer,
				holdsModifier: binding.hold !== undefined,
				instant: noHold && !rule,
				tapAtDown: Boolean(rule && rule.tapAtDown),
				nativeUnderModifier: Boolean(rule && rule.nativeUnderModifier),
				holdPastThreshold: Boolean(rule && rule.holdPastThreshold),
				roll: rollKeys.has(id) && !noHold && (tap === '' || KEY_TAPS[tap] === id),
				skipWhileDown: (rule && rule.skipWhileDown) || null,
				tapNeedsUp: TAP_NEEDS_UP[id] || null,
				tapNeedsUpAtRelease:
					tap === 'backspace' && layer ? LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE[id] || null : null,
				thresholdMs,
				loneModifier: false
			};
			config.loneModifier =
				config.mods.length > 0 &&
				!config.layer &&
				!rollKeys.has(id) &&
				!config.holdPastThreshold &&
				!config.tapAtDown &&
				!config.instant &&
				!(rule && rule.strictTap) &&
				tap !== 'one_shot_shift';
			this.byKey.set(id, config);
		}
	}

	// ============================
	// ======= 4/ Public API ======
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
				for (const mod of config.mods) {
					press(this, out, mod);
					state.emitted.push(mod);
				}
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

// ============================
// ======= 5/ Output ==========
// ============================

/**
 * Whether a key is a modifier key.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {boolean}
 */
function isModifier(self, key) {
	return self.names.modifierRole(key) !== null;
}

/**
 * Marks every held tap-hold key but one as used in a chord. An undecided roll
 * key is not, unless the cause is the pointer.
 * @param {TapHoldEngine} self
 * @param {string|null} except
 * @param {boolean} [pointer]
 */
function cancelTaps(self, except, pointer) {
	for (const [key, state] of self.held) {
		if (key !== except && (pointer || !state.undecided)) state.cancelled = true;
	}
}

/**
 * Presses a key for one more of this engine's holders; only the first sends
 * it, and not when the hand already holds it.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
function press(self, out, key) {
	const refs = (self.keyRefs.get(key) || 0) + 1;
	self.keyRefs.set(key, refs);
	if (refs === 1) {
		self.keyOrder.push(key);
		if (!self.passedDown.has(key)) out.push({ type: DOWN, key });
	}
}

/**
 * Releases a key for one holder; only the last sends it up, and only when the
 * hand does not still hold it.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
function release(self, out, key) {
	const refs = (self.keyRefs.get(key) || 0) - 1;
	if (refs > 0) {
		self.keyRefs.set(key, refs);
		return;
	}
	self.keyRefs.delete(key);
	const index = self.keyOrder.lastIndexOf(key);
	if (index >= 0) self.keyOrder.splice(index, 1);
	if (!self.passedDown.has(key)) out.push({ type: UP, key });
}

/**
 * Passes an event through, tracking what the hand holds. A key this engine
 * already holds is not pressed again.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @returns {EngineEvent[]}
 */
function pass(self, key, edge) {
	if (edge === REPEAT) return [{ type: REPEAT, key }];
	if (isModifier(self, key)) {
		if (edge === DOWN) self.modifiersDown.add(key);
		else self.modifiersDown.delete(key);
	}
	if (edge === DOWN) self.passedDown.add(key);
	else self.passedDown.delete(key);
	if (self.keyRefs.has(key)) return [];
	return [{ type: /** @type {'down'|'up'} */ (edge), key }];
}

/**
 * Whether a modifier is down: passed through, or emitted by a hold.
 * @param {TapHoldEngine} self
 * @returns {boolean}
 */
function modifierHeld(self) {
	if (self.modifiersDown.size > 0) return true;
	for (const state of self.held.values()) if (state.emitted.length > 0) return true;
	return false;
}

/**
 * Masks a lone Alt or Super hold before its release, so the tap that follows
 * does not land in a menu bar; the drivers tap F24 here.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} state
 */
function maskLoneRelease(self, out, state) {
	if (state.cancelled) return;
	for (const mod of state.emitted) {
		if (MENU_MODIFIERS.has(mod) && self.keyRefs.get(mod) === 1 && !self.passedDown.has(mod)) {
			out.push({ type: 'mask' });
			return;
		}
	}
}

/**
 * A key typed by a tap; already held, it is lifted and pressed again.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
function tapKey(self, out, key) {
	if (self.keyRefs.has(key) || self.passedDown.has(key)) {
		out.push({ type: UP, key, handoff: 'suspended' });
		out.push({ type: DOWN, key, handoff: 'restored' });
	} else {
		out.push({ type: DOWN, key });
		out.push({ type: UP, key });
	}
}

/**
 * Enters the hold's layer.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} layer
 */
function enterLayer(self, out, layer) {
	self.layerDepth += 1;
	if (self.layerDepth === 1) {
		self.layerName = layer;
		out.push({ type: 'layer', layer, active: true });
	}
}

/**
 * Leaves the hold's layer.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 */
function leaveLayer(self, out) {
	self.layerDepth = Math.max(0, self.layerDepth - 1);
	if (self.layerDepth === 0) {
		out.push({ type: 'layer', layer: self.layerName, active: false });
		self.layerName = null;
	}
}

/**
 * A key the held layer maps: the caller's layer module runs it until release.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {EngineEvent[]}
 */
function pressLayerKey(self, key) {
	self.layerKeys.set(key, self.layerName);
	return [{ type: 'layer_key', layer: self.layerName, key, edge: DOWN }];
}

/**
 * Whether the held layer maps a key.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {boolean}
 */
function layerMaps(self, key) {
	return (
		self.layerDepth > 0 && self.layerMaps !== null && self.layerMaps(self.layerName, key) === true
	);
}

// ============================
// ======= 6/ One-shot ========
// ============================

/**
 * Arms the one-shot Shift until its timeout (0: no limit).
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {number} now
 */
function armOneShot(self, out, now) {
	self.oneShotUntil = self.oneShotTimeoutMs === 0 ? Infinity : now + self.oneShotTimeoutMs;
	out.push({ type: 'one_shot_shift', until: self.oneShotUntil });
}

/**
 * Takes the one-shot Shift back from every key it still wraps.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @returns {boolean} Whether a Shift went up.
 */
function spendOneShotShift(self, out) {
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
 * Decides what an armed one-shot Shift does with a key going down
 * (one_shot_shift_core.lua resolve).
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {number} now
 * @returns {[null] | ['shift'|'text', string]} The verdict and its text.
 */
function takeOneShot(self, key, now) {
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
	const locked = self.capsLocked !== null && self.capsLocked() === true;
	const steps = locked ? null : self.planText(title);
	const step = steps && steps.length === 1 ? steps[0] : null;
	if (step && step.key === key && step.mods.length === 1 && step.mods[0] === 'shift')
		return ['shift', title];
	return ['text', title];
}

/**
 * The level keys down now (Shift, AltGr), the hand's or a hold's.
 * @param {TapHoldEngine} self
 * @returns {string[]}
 */
function heldLevelKeys(self) {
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
function typeText(self, out, text) {
	const steps = self.planText(text);
	if (!steps) {
		out.push({ type: 'text', text });
		return;
	}
	const lifted = heldLevelKeys(self);
	for (const key of lifted) out.push({ type: UP, key, handoff: 'suspended' });
	const locked = self.capsLocked !== null && self.capsLocked() === true;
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
function typeTap(self, out, key, now) {
	const [verdict, text] = takeOneShot(self, key, now);
	if (verdict === 'text') {
		typeText(self, out, /** @type {string} */ (text));
		return;
	}
	if (verdict === 'shift') press(self, out, 'left_shift');
	tapKey(self, out, key);
	if (verdict === 'shift') release(self, out, 'left_shift');
}

// ============================
// ======= 7/ Thumb taps ======
// ============================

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
function rctrlOneShotDown(self) {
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
function runTap(self, out, config, key, now) {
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

// ============================
// ======= 8/ Rollover ========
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
function resolveRoll(self, key, decision, now, released) {
	const config = self.byKey.get(key);
	const state = self.held.get(key);
	const out = [];
	const queue = state.queue;
	state.undecided = false;
	state.queue = null;
	self.undecided = null;
	if (released) self.held.delete(key);
	if (decision === 'hold') {
		for (const mod of config.mods) {
			press(self, out, mod);
			state.emitted.push(mod);
		}
		if (config.layer) {
			state.layer = true;
			enterLayer(self, out, config.layer);
		}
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

// ============================
// ======= 9/ Events ==========
// ============================

/**
 * Processes one key event (the Linux engine's local process()).
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @returns {EngineEvent[]}
 */
function processKey(self, key, edge, now) {
	const config = self.byKey.get(key);
	const out = [];
	if (edge === DOWN) self.physicalDown.add(key);
	else if (edge === UP) self.physicalDown.delete(key);

	if (self.undecided !== null && key !== self.undecided) {
		const handled = rollOtherKey(self, self.undecided, key, edge, now);
		if (handled !== null) return handled;
	}

	// A release or a repeat is activity too (Windows' A_PriorKey).
	if (edge === UP || edge === REPEAT) cancelTaps(self, key);

	const onLayer = self.layerKeys.get(key);
	if (onLayer !== undefined) {
		if (edge === UP) self.layerKeys.delete(key);
		out.push({
			type: 'layer_key',
			layer: onLayer,
			key,
			edge: /** @type {'down'|'up'|'repeat'} */ (edge)
		});
		return edge === DOWN ? [] : out;
	}

	if (self.nativeKeys.has(key)) {
		if (edge === UP) self.nativeKeys.delete(key);
		return pass(self, key, edge);
	}

	if (config) return processBound(self, config, key, edge, now, out);

	if (self.oneShotSwallowed.has(key)) {
		if (edge === UP) self.oneShotSwallowed.delete(key);
		return out;
	}

	// Any other key: a chord for every held tap-hold key.
	if (edge === DOWN) cancelTaps(self, null);
	if (edge === DOWN && layerMaps(self, key)) return pressLayerKey(self, key);

	const wrapped = self.oneShotKeys.get(key);
	if (wrapped !== undefined && edge === UP) {
		self.oneShotKeys.delete(key);
		release(self, out, key);
		if (wrapped === 'shift') release(self, out, 'left_shift');
		return out;
	}
	if (wrapped !== undefined && edge === REPEAT) {
		out.push({ type: REPEAT, key });
		return out;
	}
	if (edge === DOWN && wrapped === undefined) {
		const rolled = !isModifier(self, key) && spendOneShotShift(self, out);
		const [verdict, text] = takeOneShot(self, key, now);
		if (verdict === 'shift') {
			self.oneShotKeys.set(key, 'shift');
			press(self, out, 'left_shift');
			press(self, out, key);
			return out;
		}
		if (verdict === 'text') {
			self.oneShotSwallowed.add(key);
			typeText(self, out, /** @type {string} */ (text));
			return out;
		}
		if (rolled) {
			self.oneShotKeys.set(key, 'rolled');
			press(self, out, key);
			return out;
		}
	}
	return pass(self, key, edge);
}

/**
 * One event of a bound tap-hold key.
 * @param {TapHoldEngine} self
 * @param {object} config
 * @param {string} key
 * @param {string} edge
 * @param {number} now
 * @param {EngineEvent[]} out
 * @returns {EngineEvent[]}
 */
function processBound(self, config, key, edge, now, out) {
	if (self.instantDown.has(key)) {
		if (edge === UP) self.instantDown.delete(key);
		if (edge === REPEAT) runTap(self, out, config, key, now);
		return out;
	}
	if (edge === REPEAT) return out;
	if (edge === DOWN) {
		if (self.held.has(key)) return out;
		// Another key holds the layer: the layer's key, swallowed, or itself.
		if (self.layerDepth > 0) {
			cancelTaps(self, null);
			if (config.swallowedOnLayer) return swallowUntilRelease(self, key, now);
			if (layerMaps(self, key)) return pressLayerKey(self, key);
			self.nativeKeys.add(key);
			return pass(self, key, edge);
		}
		// LAlt's Tab under RCtrl tapping the one-shot Shift is Shift+Tab.
		if (
			config.id === 'left_alt' &&
			config.tap === 'tab' &&
			!config.holdsModifier &&
			rctrlOneShotDown(self)
		) {
			cancelTaps(self, null);
			self.instantDown.add(key);
			runTap(self, out, config, key, now);
			return out;
		}
		if ((NATIVE_UNDER_MODIFIER.has(key) || config.nativeUnderModifier) && modifierHeld(self)) {
			cancelTaps(self, null);
			self.nativeKeys.add(key);
			return pass(self, key, edge);
		}
		for (const blocker of config.skipWhileDown || []) {
			if (self.physicalDown.has(blocker)) {
				cancelTaps(self, key);
				return swallowUntilRelease(self, key, now);
			}
		}
		spendOneShotShift(self, out);
		if (config.instant) {
			cancelTaps(self, null);
			self.instantDown.add(key);
			runTap(self, out, config, key, now);
			return out;
		}
		cancelTaps(self, key);
		if (config.roll) {
			self.held.set(key, {
				downAt: now,
				cancelled: false,
				emitted: [],
				undecided: true,
				queue: []
			});
			self.undecided = key;
			return out;
		}
		const state = {
			downAt: now,
			cancelled: false,
			emitted: [],
			layer: false,
			tapped: false,
			tapBlocked: false
		};
		for (const needed of config.tapNeedsUp || [])
			if (self.physicalDown.has(needed)) state.tapBlocked = true;
		self.held.set(key, state);
		if (config.layer) {
			state.layer = true;
			enterLayer(self, out, config.layer);
		}
		if (config.holdPastThreshold) {
			state.holdPending = true;
			return out;
		}
		for (const mod of config.mods) {
			press(self, out, mod);
			state.emitted.push(mod);
		}
		if (config.tapAtDown) {
			state.tapped = true;
			runTap(self, out, config, key, now);
		}
		return out;
	}
	// Release.
	const state = self.held.get(key);
	if (!state) return [{ type: UP, key }];
	if (state.undecided) return resolveRoll(self, key, 'tap', now, true);
	self.held.delete(key);
	maskLoneRelease(self, out, state);
	for (let index = state.emitted.length - 1; index >= 0; index--)
		release(self, out, state.emitted[index]);
	if (state.layer) leaveLayer(self, out);
	const elapsed = now - state.downAt;
	let isTap =
		!state.cancelled &&
		!state.tapBlocked &&
		elapsed <= tapMaxMs(config.thresholdMs, config.loneModifier, self.loneTapMaxMs) &&
		elapsed >= self.tapMinMs;
	for (const needed of config.tapNeedsUpAtRelease || [])
		if (self.physicalDown.has(needed)) isTap = false;
	if (state.tapped || !isTap) return out;
	runTap(self, out, config, key, now);
	return out;
}
