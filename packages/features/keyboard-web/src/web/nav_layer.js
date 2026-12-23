// packages/features/keyboard-web/src/web/nav_layer.js

/**
 * ==============================================================================
 * MODULE: Navigation Layer (browser)
 * DESCRIPTION:
 * What a key pressed while a layer key is held does, for the site's emulator:
 * the recommended layer file resolved per OS (generated nav_layers.js, from
 * keymap-layers.cjs) answers a KeyboardEvent.code with its canonical
 * resolution, and this module says how a page can show it: a caret or editing
 * keystroke it applies to its own text, or an announcement naming an action
 * only the OS can run (window placement, media, Spotlight).
 *
 * FEATURES & RATIONALE:
 * 1. No second loader: the resolutions are the reference loader's, which the
 *    shared keymap_layers corpus holds to the Lua and AutoHotkey loaders.
 * 2. The drivers' repeat count: a repeat_count key sets it, a repeatable
 *    action sends its last chord that many times, every send but `none`
 *    resets it to 1, and entering the layer again starts from 1
 *    (linux/tap_hold/engine/engine.lua layer_binding_events).
 * 3. Honest emulation: a page cannot run an OS shortcut, and a synthetic
 *    KeyboardEvent moves no caret; so a press says whether its chords are
 *    text editing the page applies itself (`text`) or an action to announce
 *    by its locale label (`announce`).
 * 4. Pure and fail fast: no DOM; an unknown OS or layer, or a press outside a
 *    held layer, throws.
 * ==============================================================================
 */

import { NAV_LAYERS } from '../../_generated/web/nav_layers.js';
import { deepFreeze } from './freeze.js';

// ============================
// ======= 1/ Constants =======
// ============================

const DATA = deepFreeze(NAV_LAYERS);

/** The OSes a layer resolves for. */
export const NAV_PLATFORMS = DATA.platforms;

/** How a page shows one press. */
export const NAV_EMULATION = deepFreeze({
	TEXT: 'text',
	ANNOUNCE: 'announce',
	COUNT: 'count',
	NONE: 'none'
});

// The vocabulary groups whose actions edit the focused text.
const TEXT_GROUPS = new Set(['cursor', 'selection', 'editing']);
// The keys a page's own text model can act on; any other (F2, a volume key)
// belongs to an application or to the OS.
const TEXT_FIELD_KEYS = new Set([
	'ArrowUp',
	'ArrowDown',
	'ArrowLeft',
	'ArrowRight',
	'Home',
	'End',
	'PageUp',
	'PageDown',
	'Backspace',
	'Delete',
	'Enter',
	'Tab'
]);

(function checkGroups() {
	for (const group of TEXT_GROUPS)
		if (!DATA.groups.includes(group)) throw new Error(`nav_layer: undeclared group ${group}`);
})();

// =============================
// ======= 2/ Resolution =======
// =============================

function requireLayers(os) {
	if (!Object.hasOwn(DATA.layers, os)) throw new Error(`nav_layer: unknown OS ${String(os)}`);
	return DATA.layers[os];
}

/**
 * The layer ids of the recommended file on one OS.
 * @param {string} os windows | macos | linux.
 * @returns {string[]}
 */
export function layerIds(os) {
	return Object.keys(requireLayers(os));
}

/**
 * The resolution of one key in a layer, as the reference loader gives it.
 * @param {string} os windows | macos | linux.
 * @param {string} layerId Layer id (a tap-hold key's hold_layer).
 * @param {string} code KeyboardEvent.code.
 * @returns {object|null} { canonical, kind, chords?, count?, handler?, repeatable, action },
 *   or null when the key keeps its normal behaviour while the layer is held.
 */
export function navBinding(os, layerId, code) {
	const layers = requireLayers(os);
	if (!Object.hasOwn(layers, layerId))
		throw new Error(`nav_layer: unknown layer ${String(layerId)}`);
	if (typeof code !== 'string') throw new TypeError('nav_layer: a KeyboardEvent.code is required');
	return Object.hasOwn(layers[layerId], code) ? layers[layerId][code] : null;
}

/**
 * The vocabulary action a binding names, with its editor group and label key.
 * @param {string} id Action id.
 * @returns {{group: string, label_key: string, repeatable: boolean}}
 */
export function navAction(id) {
	if (!Object.hasOwn(DATA.actions, id)) throw new Error(`nav_layer: unknown action ${String(id)}`);
	return DATA.actions[id];
}

/** How a page shows a binding. */
function emulationOf(binding) {
	if (binding.kind === 'repeat_count') return NAV_EMULATION.COUNT;
	if (binding.kind === 'none') return NAV_EMULATION.NONE;
	if (binding.kind === 'call') return NAV_EMULATION.ANNOUNCE;
	const textKeys = binding.chords.every((chord) => TEXT_FIELD_KEYS.has(chord.key));
	const textGroup = binding.action === null || TEXT_GROUPS.has(navAction(binding.action).group);
	return textKeys && textGroup ? NAV_EMULATION.TEXT : NAV_EMULATION.ANNOUNCE;
}

// ========================
// ======= 3/ Layer =======
// ========================

/**
 * What a key does in the layer.
 * @typedef {{code: string, canonical: string, kind: string, action: string|null,
 *   labelKey: string|null, group: string|null, handler: string|null, emulation: string,
 *   chords: readonly {key: string, mods?: readonly string[]}[]}} NavPress
 *   `chords` is what the driver sends, the repeat count applied.
 */

/**
 * Creates the state of one layer: its repeat count while it is held.
 * @param {{os: string, layer: string}} options The OS emulated and the layer id.
 * @returns The layer: enter, leave, held, count and press.
 */
export function createNavLayer(options) {
	const { os, layer } = options || {};
	const bindings = requireLayers(os);
	if (!Object.hasOwn(bindings, layer)) throw new Error(`nav_layer: unknown layer ${String(layer)}`);
	let held = false;
	let count = 1;

	return Object.freeze({
		/** Whether the layer key is held. */
		get held() {
			return held;
		},
		/** The repeat count the next repeatable action uses. */
		get count() {
			return count;
		},
		/** The layer key went down: every hold starts at a count of 1. */
		enter() {
			if (held) throw new Error('nav_layer: the layer is already held');
			held = true;
			count = 1;
		},
		/** The layer key went up: a count no action used is forgotten. */
		leave() {
			if (!held) throw new Error('nav_layer: the layer is not held');
			held = false;
			count = 1;
		},
		/**
		 * One key pressed while the layer is held.
		 * @param {string} code KeyboardEvent.code.
		 * @returns {NavPress|null} Null when the key keeps its normal behaviour.
		 */
		press(code) {
			if (!held) throw new Error('nav_layer: a layer press needs the layer held');
			const binding = navBinding(os, layer, code);
			if (binding === null) return null;
			const action = binding.action ? navAction(binding.action) : null;
			const emulation = emulationOf(binding);
			let chords = [];
			if (binding.kind === 'repeat_count') count = binding.count;
			else if (binding.kind !== 'none') {
				if (binding.kind === 'keystroke') {
					const last = binding.chords.at(-1);
					const times = binding.repeatable ? count : 1;
					chords = [...binding.chords.slice(0, -1), ...Array(times).fill(last)];
				}
				// Every send resets the count, a native call included.
				count = 1;
			}
			return Object.freeze({
				code,
				canonical: binding.canonical,
				kind: binding.kind,
				action: binding.action || null,
				labelKey: action ? action.label_key : null,
				group: action ? action.group : null,
				handler: binding.handler || null,
				emulation,
				chords: Object.freeze(chords)
			});
		}
	});
}
