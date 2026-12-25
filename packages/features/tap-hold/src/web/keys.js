// packages/features/tap-hold/src/web/keys.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Key Names (web)
 * DESCRIPTION:
 * Names every physical key the browser engine reads and emits. A key of the
 * shared tap-hold catalogue ([tap_hold.catalog] of
 * the shared tap_hold/data/defaults.toml) is named by its catalogue
 * id (caps_lock, left_alt, right_ctrl), every other key by its W3C
 * KeyboardEvent.code (KeyA, ArrowRight, MetaRight).
 *
 * FEATURES & RATIONALE:
 * 1. One spelling for the engine's input and output: the hold of CapsLock
 *    emits left_ctrl, the same name a physical left Ctrl reads as, so the
 *    engine can tell when the hand and a hold keep one key down, as the Linux
 *    engine does with one evdev code.
 * 2. The code of each catalogue key comes from the generated projection
 *    (_generated/web/tap_hold_data.js), derived from physical_keys.json, never
 *    from a table of this module.
 * 3. Pure: no DOM; the page passes KeyboardEvent.code strings in.
 * ==============================================================================
 */

// ============================
// ======= 1/ Key names =======
// ============================

/**
 * @typedef {object} KeyNames
 * @property {(code: string) => string} keyOfCode The engine key of a KeyboardEvent.code.
 * @property {(key: string) => string} codeOfKey The KeyboardEvent.code of an engine key.
 * @property {(key: string) => (string|null)} modifierRole The hold-picker role of a modifier key, or null.
 * @property {ReadonlySet<string>} catalogIds Every catalogue id the engine handles.
 */

/**
 * Builds the key naming of one data projection.
 * @param {import('../../_generated/web/tap_hold_data.js').TapHoldData} defaults The generated TAP_HOLD_DATA.
 * @returns {KeyNames} The naming functions.
 */
export function createKeyNames(defaults) {
	if (!defaults || !Array.isArray(defaults.catalog) || !defaults.modifier_keys) {
		throw new TypeError('createKeyNames needs the generated TAP_HOLD_DATA');
	}
	const idOfCode = new Map();
	const codeOfId = new Map();
	for (const entry of defaults.catalog) {
		idOfCode.set(entry.code, entry.id);
		codeOfId.set(entry.id, entry.code);
	}
	const roles = new Map(
		Object.entries(defaults.modifier_keys).map(([key, value]) => [key, value.role])
	);
	return Object.freeze({
		keyOfCode(code) {
			if (typeof code !== 'string' || code === '')
				throw new TypeError('a KeyboardEvent.code is required');
			return idOfCode.get(code) || code;
		},
		codeOfKey(key) {
			if (typeof key !== 'string' || key === '') throw new TypeError('a key name is required');
			return codeOfId.get(key) || key;
		},
		modifierRole(key) {
			return roles.get(key) || null;
		},
		catalogIds: new Set(codeOfId.keys())
	});
}
