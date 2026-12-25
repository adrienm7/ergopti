// packages/features/tap-hold/src/web/bindings.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Bindings (web)
 * DESCRIPTION:
 * Compiles the bindings a caller gives (catalogue id to tap, hold, layer and
 * threshold) into what the engine decides with, as the Linux engine's M.new
 * does, and checks every option on the way.
 *
 * FEATURES & RATIONALE:
 * 1. The rules by key are the Windows hotkeys' (the Linux engine's
 *    NO_HOLD_BY_KEY names the AHK source of each row).
 * 2. Fail fast: an unknown key, modifier or layer, a binding holding both a
 *    modifier and a layer, or a delay out of bounds throws.
 * ==============================================================================
 */

// ============================
// ======= 1/ Rules ===========
// ============================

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

// What a rule of the two tables above leaves unsaid.
const RULE_DEFAULTS = Object.freeze({
	own: false,
	mods: [],
	strictTap: false,
	tapAtDown: false,
	nativeUnderModifier: false,
	holdPastThreshold: false,
	skipWhileDown: []
});

// LCtrl taps only with CapsLock and LAlt up at its press (lshift_lctrl.ahk 3.1).
const TAP_NEEDS_UP = Object.freeze({ left_ctrl: ['caps_lock', 'left_alt'] });
// LAlt tapping Backspace with a layer hold taps only with CapsLock up at its
// release (lalt.ahk 4.5).
const LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE = Object.freeze({ left_alt: ['caps_lock'] });
// The keys the layer swallows while another key holds it (nav_layer.ahk).
const SWALLOWED_ON_LAYER = Object.freeze({ left_alt: { tap: 'backspace', layer: 'nav' } });

/** Tap actions that are a single key, typed through the engine like the key. */
export const KEY_TAPS = Object.freeze({
	enter: 'enter',
	tab: 'tab',
	backspace: 'backspace',
	escape: 'escape',
	delete: 'delete',
	space: 'space',
	caps_lock: 'caps_lock'
});

// =============================
// ======= 2/ Validation =======
// =============================

/**
 * Requires a whole number of milliseconds within bounds.
 * @param {string} name Option name.
 * @param {unknown} value Candidate.
 * @param {number} min Lower bound.
 * @param {number} max Upper bound.
 * @returns {number} The value.
 */
export function requireMs(name, value, min, max) {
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
export function optionalFunction(name, value) {
	if (value === undefined || value === null) return null;
	if (typeof value !== 'function') throw new TypeError(`${name} must be a function`);
	return value;
}

// ==============================
// ======= 3/ Compilation =======
// ==============================

/**
 * The keys a binding's hold keeps down, by the side Windows holds.
 * @param {string} id Catalogue id.
 * @param {import('./engine.js').Binding} binding
 * @param {string[]} allowed The hold-picker modifiers.
 * @returns {string[]} Engine key names.
 */
function holdModifiers(id, binding, allowed) {
	if (binding.hold === undefined) return [];
	if (typeof binding.hold !== 'string' || binding.hold === '')
		throw new TypeError(`binding '${id}': hold must be a non-empty string`);
	const own = OWN_SIDE_MODIFIER[id] || {};
	return binding.hold.split('+').map((part) => {
		if (!allowed.includes(part))
			throw new RangeError(`binding '${id}': '${part}' is not a hold-picker modifier`);
		return own[part] || HOLD_KEY_OF_MODIFIER[part];
	});
}

/**
 * The layer a binding's hold enters.
 * @param {string} id Catalogue id.
 * @param {import('./engine.js').Binding} binding
 * @param {string[]} allowed The hold-picker layers.
 * @param {string[]} mods The modifiers the same binding holds.
 * @returns {string|null}
 */
function holdLayer(id, binding, allowed, mods) {
	if (binding.hold_layer === undefined) return null;
	if (!allowed.includes(binding.hold_layer))
		throw new RangeError(`binding '${id}': '${binding.hold_layer}' is not a hold-picker layer`);
	if (mods.length > 0) throw new RangeError(`binding '${id}' holds both a modifier and a layer`);
	return binding.hold_layer;
}

/**
 * The tap a binding names, '' for the key itself.
 * @param {string} id Catalogue id.
 * @param {import('./engine.js').Binding} binding
 * @param {boolean} knowsLayout Whether the caller says what a key types.
 * @returns {string}
 */
function tapOf(id, binding, knowsLayout) {
	if (binding.tap === undefined) return '';
	if (typeof binding.tap !== 'string' || binding.tap === '')
		throw new TypeError(`binding '${id}': tap must be a non-empty string`);
	if (binding.tap === 'one_shot_shift' && !knowsLayout)
		throw new TypeError(
			"a one-shot Shift needs keyText, planText and oneShotResult: what a key types is the layout's to say"
		);
	return binding.tap;
}

/**
 * What a key with a tap and no hold does while it is down, or null.
 * @param {string} id Catalogue id.
 * @param {string} tap
 * @returns {object|null}
 */
function ruleWithoutHold(id, tap) {
	return (NO_HOLD_BY_TAP[id] || {})[tap] || NO_HOLD_BY_KEY[id] || null;
}

/**
 * Whether the layer swallows a key's press while another key holds it.
 * @param {string} id Catalogue id.
 * @param {string} tap
 * @param {string|null} layer
 * @returns {boolean}
 */
function isSwallowedOnLayer(id, tap, layer) {
	const swallowed = SWALLOWED_ON_LAYER[id];
	return swallowed !== undefined && tap === swallowed.tap && layer === swallowed.layer;
}

/**
 * The keys a tap needs up at its release.
 * @param {string} id Catalogue id.
 * @param {string} tap
 * @param {string|null} layer
 * @returns {string[]}
 */
function needsUpAtRelease(id, tap, layer) {
	if (tap !== 'backspace' || layer === null) return [];
	return LAYER_BACKSPACE_TAP_NEEDS_UP_AT_RELEASE[id] || [];
}

/**
 * Whether a key is a modifier pressed alone, which taps up to loneTapMaxMs.
 * @param {object} config The compiled key.
 * @param {boolean} rolls Whether the key is a rollover key.
 * @param {boolean} strictTap Whether its rule keeps the plain threshold.
 * @returns {boolean}
 */
function isLoneModifier(config, rolls, strictTap) {
	return (
		config.mods.length > 0 &&
		!config.layer &&
		!rolls &&
		!config.holdPastThreshold &&
		!config.tapAtDown &&
		!config.instant &&
		!strictTap &&
		config.tap !== 'one_shot_shift'
	);
}

/**
 * Compiles one binding.
 * @param {string} id Catalogue id.
 * @param {import('./engine.js').Binding} binding An enabled binding.
 * @param {{picker: {modifiers: string[], layers: string[]}, maxMs: number,
 *   rollKeys: Set<string>, knowsLayout: boolean}} context What every binding shares.
 * @returns {object|null} Null for a native tap with no hold: the key itself, left alone.
 */
function compileBinding(id, binding, context) {
	const { picker, maxMs, rollKeys, knowsLayout } = context;
	const thresholdMs = requireMs(`${id}.threshold_ms`, binding.threshold_ms, 1, maxMs);
	const heldMods = holdModifiers(id, binding, picker.modifiers);
	const layer = holdLayer(id, binding, picker.layers, heldMods);
	const tap = tapOf(id, binding, knowsLayout);
	const noHold = heldMods.length === 0 && layer === null;
	if (tap === '' && noHold) return null;
	const found = noHold ? ruleWithoutHold(id, tap) : null;
	const rule = { ...RULE_DEFAULTS, ...found };
	const ruleMods = rule.own ? [id] : rule.mods;
	const rolls = rollKeys.has(id);
	const config = {
		id,
		tap,
		mods: noHold ? ruleMods : heldMods,
		layer,
		swallowedOnLayer: isSwallowedOnLayer(id, tap, layer),
		holdsModifier: binding.hold !== undefined,
		instant: noHold && found === null,
		tapAtDown: rule.tapAtDown,
		nativeUnderModifier: rule.nativeUnderModifier,
		holdPastThreshold: rule.holdPastThreshold,
		roll: rolls && !noHold && (tap === '' || KEY_TAPS[tap] === id),
		skipWhileDown: rule.skipWhileDown,
		tapNeedsUp: TAP_NEEDS_UP[id] || [],
		tapNeedsUpAtRelease: needsUpAtRelease(id, tap, layer),
		thresholdMs
	};
	return { ...config, loneModifier: isLoneModifier(config, rolls, rule.strictTap) };
}

/**
 * Compiles the bindings as the Linux engine's M.new does.
 * @param {Record<string, import('./engine.js').Binding>} bindings Catalogue id -> binding.
 * @param {import('../../_generated/web/tap_hold_data.js').TapHoldData} defaults The generated data.
 * @param {ReadonlySet<string>} catalogIds Every catalogue id the engine handles.
 * @param {boolean} knowsLayout Whether keyText, planText and oneShotResult are given.
 * @returns {Map<string, object>} Catalogue id -> compiled key, the keys left alone absent.
 */
export function compileBindings(bindings, defaults, catalogIds, knowsLayout) {
	if (!bindings || typeof bindings !== 'object')
		throw new TypeError('options.bindings must be an object');
	const context = {
		picker: defaults.hold_picker,
		maxMs: defaults.timings.max_activation_ms,
		rollKeys: new Set(defaults.rollover_keys),
		knowsLayout
	};
	const byKey = new Map();
	for (const [id, binding] of Object.entries(bindings)) {
		if (!catalogIds.has(id)) throw new RangeError(`'${id}' is no tap-hold catalogue key`);
		if (!binding || typeof binding !== 'object')
			throw new TypeError(`binding '${id}' must be an object`);
		if (binding.enabled === false) continue;
		const config = compileBinding(id, binding, context);
		if (config !== null) byKey.set(id, config);
	}
	return byKey;
}
