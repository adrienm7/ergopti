// tools/test/svelte-site/support/site-keyboard-options-fixture.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Drawing Fixture
 * DESCRIPTION:
 * The models, the stores and the character frequencies siteKeyboard.js draws
 * from, written here so each heat step is worked out by hand and each store has
 * one reason to be left alone.
 * ==============================================================================
 */

import { writable } from 'svelte/store';

import { load, mockImport } from './site-lib-loader.mjs';

/** The exports of the stores module: drawings, and values that are none. */
export const stores = {
	nothing: null,
	missing: undefined,
	list: ['x'],
	word: 'x',
	empty: writable(null),
	unset: writable(undefined),
	callable: writable(Object.assign(() => {}, { emplacement: 'x', plus: 'no', layer: 'Layer' })),
	foreign: writable({ plus: 'no', layer: 'Layer' }),
	standard: writable({}),
	plus: writable({}),
	layoutModels: writable()
};
globalThis.__stores = stores;

const SITE = 'keyboard/siteKeyboard.js';
mockImport(SITE, '$app/paths', 'export const asset = (file) => file;');
mockImport(
	SITE,
	'#lib/stores_infos.js',
	`export const { ${Object.keys(stores).join(', ')} } = globalThis.__stores;`
);
mockImport(
	SITE,
	'#lib/keyboard/data/characterFrequencies.json',
	`export default ${JSON.stringify({ a: 24, b: 9, c: 5, d: 4, '\t': 24 })};`
);

export const site = await load(SITE);

export const text = (value) => ({ kind: 'text', text: value });
export const dead = (state, terminator) => ({ kind: 'dead', state, terminator });
const deadKey = (state, terminator) => ({ state, terminator, keys: {} });

export const STANDARD = {
	combinations: { shift: 'shift', option: 'option' },
	keys: {
		Digit1: { base: text('a') },
		KeyA: { base: text('a'), shift: text('A') },
		KeyB: { base: text('b') },
		KeyC: { base: text('c') },
		KeyD: { base: text('d') },
		KeyE: { base: text('z') },
		KeyF: { shift: text('a') },
		KeyG: { base: dead('circ', '^') },
		KeyH: { base: { kind: 'control', text: '\t' } }
	},
	deadKeys: { circ: deadKey('circ', '\u0302'), std: deadKey('std', '~') }
};
export const PLUS = {
	combinations: { shift: 'shift' },
	keys: { KeyA: { base: text('d') }, KeyB: { base: text('a') } },
	deadKeys: { circ: deadKey('circ', '^') }
};
export const TAP_HOLD = {
	apple_iso: { KeyA: { tap: 'cut', classes: ['own'] }, Space: { tap: 'tab' } },
	ergodox: { L_T0: { tap: 'cut' } }
};
export const HOTSTRINGS = {
	comma: { KeyA: { symbol: 'ka', name: 'ka' } },
	suffixes_a: { KeyB: { symbol: 'able', name: 'able' } }
};
export const MODELS = {
	name: 'Ergopti v2.2',
	standard: STANDARD,
	plus: PLUS,
	tapHold: TAP_HOLD,
	hotstrings: HOTSTRINGS
};
export const ALONE = {
	name: 'Bépo',
	standard: STANDARD,
	plus: null,
	tapHold: null,
	hotstrings: null
};
export const LABELS = {
	layers: {
		keycap: 'Touches',
		base: 'Normale',
		shift: 'Maj',
		option: 'AltGr',
		shift_option: 'Maj AltGr',
		command: 'Raccourcis',
		layer: 'Navigation',
		comma: 'Virgule',
		suffixes_a: 'Suffixes',
		caps: 'Verr'
	},
	deadKeyChoice: 'Touche morte',
	frequencyTitle: 'Fréquence',
	frequencyLow: 'rare',
	frequencyHigh: 'fréquent'
};
export const NAV = { name: 'Navigation', keys: {} };

/** A store's value: the board of the site, one flat colour, the keycap view. */
const config = (changes = {}) => ({
	plus: 'no',
	type: 'apple_iso',
	layer: 'Visuel',
	color: 'no',
	...changes
});
export const options = (changes, models = MODELS, nav = null, extra) =>
	site.keyboardOptions(models, config(changes), nav, LABELS, extra);

export const KEYCAP = { slots: ['base', 'shift'], keycap: true };

/** Ergopti's ErgoDox: the ISO key each position shows, then its function keys. */
export const REMAP = {
	KeyZ: 'IntlBackslash',
	KeyX: 'KeyZ',
	KeyC: 'KeyX',
	KeyV: 'KeyC',
	KeyB: 'KeyG',
	KeyG: 'KeyV',
	KeyH: 'KeyN',
	KeyN: 'KeyH',
	BracketLeft: 'Backslash',
	Quote: 'BracketLeft',
	ShiftRight: 'BracketRight',
	L_B3: 'Equal',
	L_B4: 'KeyB',
	R_B4: 'Quote',
	R_B3: { code: 'KeyO', layer: 'option' },
	R_I0: null,
	R_I1: null,
	R_I2: null
};
export const FUNCTION_KEYS = Object.fromEntries(
	Object.entries({
		Tab: 'copy',
		CapsLock: 'paste',
		ShiftLeft: 'cut',
		L_B0: 'alt_tab',
		L_T0: 'control',
		L_T1: 'alt',
		L_T2: 'delete',
		L_T3: 'enter',
		L_T4: 'space',
		L_T5: 'backspace',
		R_T0: 'control',
		R_T1: 'escape',
		R_T2: 'meta',
		R_T3: 'tab',
		R_T4: 'alt_graph',
		R_T5: 'shift'
	}).map(([id, legend]) => [id, { legend }])
);
