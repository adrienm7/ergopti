// packages/layout/layouts/src/web/index.js

/**
 * ==============================================================================
 * MODULE: Layouts Web Adapter
 * DESCRIPTION:
 * The public entry of the layouts module in the browser: list the registry's
 * layouts, compile one from its .keylayout text and type on it with physical
 * key presses, as the drivers' keylayout emulation does. A page imports this
 * entry only; the emulation steps stay available for a caller that needs them.
 *
 * FEATURES & RATIONALE:
 * 1. The .keylayout is read by @ergopti/keyviz (readKeylayout, the admitted
 *    web reader), so the drawing and the typing read one parse of one file.
 * 2. The shared tables and the [layout] defaults come from the generated web
 *    data (the layouts web emulation data generator), never copied.
 * 3. createTypist is the small object a page holds: press, legend, reset,
 *    pending, configure. It throws on an unknown layout or setting.
 * ==============================================================================
 */

import { readKeylayout } from '@ergopti/keyviz';
import {
	CATALOGUE,
	LAYOUT_DEFAULTS,
	MAC_KEYCODES,
	PHYSICAL_KEYS
} from '../../_generated/web/emulation_data.js';
import * as emulation from './keylayout_emulation.js';

export { CATALOGUE, LAYOUT_DEFAULTS, MAC_KEYCODES, PHYSICAL_KEYS };
export { emulation };
export { NUMBER_ROW_MODES } from './number_row_policy.js';
export { ROW_IDS } from './rows_policy.js';
export const { PASS, TYPE, TYPE_PASS, SHORTCUT, NEUTRAL } = emulation;

// ============================
// ======= 1/ Catalogue =======
// ============================

/**
 * The registry entry of a layout.
 * @param {string} id - A registry id (ergopti, ergopti_plus, bepo, ergol...).
 * @returns {{id: string, name: string, family: string, file: string,
 *   keycode_convention: string, geometry: string, variants: string[]}}
 */
export function catalogueEntry(id) {
	const entry = CATALOGUE.find((layout) => layout.id === id);
	if (!entry) throw new Error(`The layout registry holds no layout ${id}.`);
	return entry;
}

// The row map is the same for every layout: computed once.
let rows = null;

/**
 * Compiles a layout from its .keylayout text.
 * @param {string} text - The .keylayout file's text.
 * @param {string} convention - Its keycode_convention (the registry entry's).
 * @param {{composer?: boolean}} [options]
 * @returns {object} The compiled model the typist runs.
 */
export function compileLayout(text, convention, options) {
	return emulation.compile(readKeylayout(text), MAC_KEYCODES, convention, options);
}

// ============================
// ======= 2/ Typist ==========
// ============================

/**
 * The [layout] settings with the manifest defaults under the caller's values.
 * @param {object} [overrides] - Any of base, alt_gr, number_row, edges, layout.{emulate_<row>}, accented.
 * @returns {object}
 */
export function layoutSettings(overrides = {}) {
	return {
		...LAYOUT_DEFAULTS,
		...overrides,
		layout: { ...LAYOUT_DEFAULTS.layout, ...(overrides.layout || {}) }
	};
}

/**
 * A typist for one compiled layout.
 * @param {object} model - compileLayout's model.
 * @param {object} [settings] - layoutSettings overrides.
 * @returns {{press: Function, legend: Function, reset: Function, pending: Function,
 *   pendingText: Function, configure: Function, numberRow: object, model: object}}
 */
export function createTypist(model, settings) {
	if (rows === null) rows = emulation.rowMap(PHYSICAL_KEYS);
	const session = emulation.newSession(model, rows);
	let numberRow = emulation.configure(session, layoutSettings(settings));
	return {
		model,
		/**
		 * Decides one physical press.
		 * @param {string} code - KeyboardEvent.code.
		 * @param {{shift?: boolean, caps?: boolean, option?: boolean, ctrl?: boolean, alt?: boolean, win?: boolean}} [held]
		 * @param {string} [native] - What the visitor's own layout types (KeyboardEvent.key), to
		 *   complete a pending dead key on a key the emulation leaves alone.
		 * @returns {{decision: string, text: string|null}}
		 */
		press: (code, held, native) => emulation.decide(session, code, held, native),
		/** What a key types unshifted from rest ('' for a key left to the OS). */
		legend: (code) => emulation.legend(session, code),
		/** Drops a pending dead key (a click elsewhere, another field). */
		reset: () => emulation.reset(session),
		/** Ends a pending dead key: its terminator, '' when none was pending. */
		flush: () => emulation.flush(session),
		/** Whether a dead key waits. */
		pending: () => emulation.pending(session),
		/** The waiting dead key's own character, or null. */
		pendingText: () => emulation.pendingText(session),
		/** The number-row ordering in effect, without and with CapsLock. */
		get numberRow() {
			return numberRow;
		},
		/** Applies other [layout] settings. */
		configure(next) {
			numberRow = emulation.configure(session, layoutSettings(next));
			return numberRow;
		}
	};
}
