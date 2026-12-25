// packages/features/tap-hold/src/web/strokes.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Stroke Reader (web)
 * DESCRIPTION:
 * Reads the key events the engine emits as the keystrokes an application
 * receives: each press of a key that is not a modifier, with the modifiers
 * down at that moment, as the shared decision corpus spells them (the
 * modifiers in the [tap_hold.hold_picker] order, then the key, joined by
 * "+": ctrl+shift+a).
 *
 * FEATURES & RATIONALE:
 * 1. A page shows « Ctrl+A » where a visitor's chord lands, and the parity test
 *    compares the corpus with the same reading the Lua contract makes
 *    (_shared/tests/lua/keyboard/tap_hold_decision_contract.lua).
 * 2. Stateful across calls: a modifier pressed in one batch is still down for
 *    the next one, as an application sees it.
 * ==============================================================================
 */

import { createKeyNames } from './keys.js';

// ============================
// ======= 1/ Reader ==========
// ============================

/**
 * @typedef {object} Stroke
 * @property {string} key The key pressed.
 * @property {string[]} mods The hold-picker modifiers down, in picker order.
 */

/**
 * Creates a reader that follows the modifiers across event batches.
 * @param {import('../../_generated/web/tap_hold_data.js').TapHoldData} defaults The generated TAP_HOLD_DATA.
 * @returns {{read: (events: import('./engine.js').EngineEvent[]) => Stroke[], down: () => string[]}}
 */
export function createStrokeReader(defaults) {
	const names = createKeyNames(defaults);
	const order = defaults.hold_picker.modifiers;
	const modsDown = new Set();
	return {
		read(events) {
			if (!Array.isArray(events))
				throw new TypeError('read() takes the events the engine returned');
			const strokes = [];
			for (const event of events) {
				if (event.type !== 'down' && event.type !== 'up') continue;
				if (names.modifierRole(event.key) !== null) {
					if (event.type === 'down') modsDown.add(event.key);
					else modsDown.delete(event.key);
					continue;
				}
				if (event.type !== 'down') continue;
				const roles = new Set([...modsDown].map((key) => names.modifierRole(key)));
				strokes.push({ key: event.key, mods: order.filter((role) => roles.has(role)) });
			}
			return strokes;
		},
		down() {
			return [...modsDown];
		}
	};
}

/**
 * Spells a stroke as the corpus does: modifiers then key, joined by "+".
 * @param {Stroke} stroke The stroke.
 * @returns {string} The spelling.
 */
export function spellStroke(stroke) {
	return [...stroke.mods, stroke.key].join('+');
}
