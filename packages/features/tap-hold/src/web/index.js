// packages/features/tap-hold/src/web/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/tap-hold (web entry)
 * DESCRIPTION:
 * The public entry of the browser tap-hold engine: the decision engine, the
 * key naming, the stroke reader and the generated shared data (catalogue,
 * timings, the shipped preset). Nothing else of the package is imported from
 * outside it.
 *
 * FEATURES & RATIONALE:
 * 1. Tree-shakeable named exports, no side effect at import.
 * 2. recommendedBindings() hands out a copy of the shipped preset
 *    ([tap_hold.keys.*] at the global delay), so a page can edit it freely.
 * ==============================================================================
 */

import { TAP_HOLD_DATA } from '../../_generated/web/tap_hold_data.js';

export { TAP_HOLD_DATA };
export { createTapHoldEngine, TapHoldEngine } from './engine.js';
export { tapMaxMs } from './events.js';
export { createOneShotResult, titleCase } from './one_shot.js';
export { createKeyNames } from './keys.js';
export { createStrokeReader, spellStroke } from './strokes.js';

// ============================
// ======= 1/ Preset ==========
// ============================

/**
 * The shipped Ergopti tap-hold preset, as engine bindings.
 * @param {import('../../_generated/web/tap_hold_data.js').TapHoldData} [defaults] The data; TAP_HOLD_DATA when absent.
 * @returns {Record<string, import('./engine.js').Binding>} A fresh, mutable copy.
 */
export function recommendedBindings(defaults = TAP_HOLD_DATA) {
	if (!defaults || typeof defaults.preset !== 'object')
		throw new TypeError('the data has no preset');
	return JSON.parse(JSON.stringify(defaults.preset));
}
