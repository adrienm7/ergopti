// packages/features/keyboard-web/src/web/freeze.js

/**
 * ==============================================================================
 * MODULE: Deep Freeze
 * DESCRIPTION:
 * Freezes a generated projection before a module hands it out, so a caller
 * cannot change the shared defaults every other caller reads.
 *
 * FEATURES & RATIONALE:
 * 1. One owner per datum: the generated files are the only source of the
 *    defaults; freezing them keeps a page from editing them in place.
 * ==============================================================================
 */

// ===========================
// ======= 1/ Freezing =======
// ===========================

/**
 * Freezes a plain JSON value and everything it holds.
 * @template T
 * @param {T} value A JSON value (object, array or primitive).
 * @returns {T} The same value, frozen.
 */
export function deepFreeze(value) {
	if (value !== null && typeof value === 'object' && !Object.isFrozen(value)) {
		for (const item of Object.values(value)) deepFreeze(item);
		Object.freeze(value);
	}
	return value;
}
