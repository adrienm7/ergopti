// apps/site/src/web/lib/server/layout-keys.server.js

/**
 * ==============================================================================
 * MODULE: Layout Keys
 * DESCRIPTION:
 * What any layout of the repository types on each key, read from its file: the
 * keys its letters are on, how each symbol is reached, and its drawing.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { buildViewModel, getGeometry, parseKeylayout, renderSvg } from '@ergopti/keyviz';
import { REFERENCE_CONVENTION, referenceFile } from '../keyboard/referenceLayouts.js';
import { SITE_GEOMETRY } from '../keyboard/siteGeometry.js';
import { repoPaths } from './driver-files.server.js';

/** The physical keys the eight fingers rest on, left to right. */
export const HOME_KEYS = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];
/** The ways to type a character with one press, the simplest first. */
export const LAYERS = Object.freeze(['base', 'shift', 'option']);
/** The symbols of the usual programming languages. */
export const CODE_SYMBOLS = Object.freeze([...'{}[]()<>/\\|&*+-=_;:"\'#@$%^~!?`.,']);
export const DIGITS = '0123456789';
const LETTER = /^[a-z]$/;
/** Where the keys of the three letter rows are on the drawing: under the top row, above the space bar. */
const TOP_ROW = 'KeyQ';
const BOTTOM_ROW = 'KeyZ';

const geometry = getGeometry(SITE_GEOMETRY);

/**
 * A layout of the registry, as keyviz reads it.
 * @param {string} id The layout's folder in the registry.
 * @param {string} [convention] What its file means by the keys left of 1 and right of the left
 *   Shift, as the registry declares it.
 * @returns {object} The keyviz model.
 */
export function registryLayout(id, convention = 'iso') {
	const file = repoPaths.abs('layouts.registry', id, `${id}.keylayout`);
	return parseKeylayout(readFileSync(file, 'utf8'), { convention });
}

/**
 * A usual layout no file of the registry holds, from the .keylayout the repository generates.
 * @param {string} id The layout, by its id in referenceLayouts.js.
 * @returns {object} The keyviz model.
 */
export function referenceLayout(id) {
	const text = readFileSync(repoPaths.abs('layouts.reference', referenceFile(id)), 'utf8');
	return parseKeylayout(text, { convention: REFERENCE_CONVENTION });
}

/**
 * A layout as keyviz reads it, from the keys our analyzer measures.
 * @param {string} name Its name.
 * @param {Object<string, string|{dead: string}>} keys What each key types alone (layout_metrics.json).
 * @returns {object} The keyviz model, with that layer only.
 */
export function modelOfKeys(name, keys) {
	const legend = (typed) =>
		typeof typed === 'string'
			? { kind: 'text', text: typed }
			: { kind: 'dead', state: 'dead', terminator: typed.dead };
	return {
		name,
		convention: 'iso',
		layers: ['base'],
		combinations: {},
		deadKeys: {},
		unmappedCodes: [],
		keys: Object.fromEntries(
			Object.entries(keys).map(([code, typed]) => [code, { base: legend(typed) }])
		)
	};
}

/**
 * The key each letter is on.
 * @param {object} model A layout, as keyviz reads it.
 * @returns {Map<string, string>} Letter to key code.
 */
export function letterKeys(model) {
	const keys = new Map();
	for (const [code, { base }] of Object.entries(model.keys))
		if (LETTER.test(base?.text ?? '') && !keys.has(base.text)) keys.set(base.text, code);
	return keys;
}

/**
 * The letters two layouts have on the same key.
 * @param {Map<string, string>} first The keys of a layout's letters.
 * @param {Map<string, string>} second Those of the other.
 * @returns {string[]} The letters.
 */
export const sharedLetters = (first, second) =>
	[...first].filter(([letter, code]) => second.get(letter) === code).map(([letter]) => letter);

/**
 * How a layout types a character with one press, at the simplest.
 * @param {object} model A layout, from registryLayout.
 * @param {string} character The character.
 * @returns {{layer: string, code: string}|null} The layer and the key, null when it takes more.
 */
export function wayToType(model, character) {
	for (const layer of LAYERS) {
		const key = Object.entries(model.keys).find(([, layers]) => layers[layer]?.text === character);
		if (key) return { layer, code: key[0] };
	}
	return null;
}

/** The geometry's description of a key. */
function keyAt(code) {
	const key = geometry.keys.find((candidate) => candidate.code === code);
	if (!key) throw new Error(`layout keys: the drawn keyboard has no key ${code}`);
	return key;
}

/**
 * The hand that types a key.
 * @param {string} code A key code.
 * @returns {string} `left` or `right`.
 */
export const handOf = (code) => keyAt(code).hand;

/**
 * Whether a key is on one of the three rows of letters.
 * @param {string} code A key code.
 * @returns {boolean} False for the row of digits.
 */
export function isOnLetterRows(code) {
	const { y } = keyAt(code);
	return y >= keyAt(TOP_ROW).y && y <= keyAt(BOTTOM_ROW).y;
}

/**
 * A layout as a picture: a static SVG with no focus stop and no name of its
 * own, for a figure that describes it.
 * @param {object} model A layout, as keyviz reads it.
 * @param {object} layers What it shows, as keyviz's view model takes it.
 * @param {string} id The drawing's own name on its page.
 * @returns {string} SVG.
 */
export function stillBoard(model, layers, id) {
	return pictureOf(renderSvg(buildViewModel(model, geometry, layers), { keyRole: 'img', id }));
}

/**
 * A drawing of keyviz without its focus stops, names and data, for a figure that describes it.
 * @param {string} svg The drawing, its keys drawn as images.
 * @returns {string} SVG.
 */
export function pictureOf(svg) {
	return (
		svg
			.replace(/<desc[\s\S]*?<\/desc>/g, '')
			.replace(/ (?:tabindex|role|aria-[a-z]+|data-code|data-key-id)="[^"]*"/g, '')
			// Attributes any stylesheet overrides: without one, a key is an outline, not a black block.
			.replace(/class="keyviz-cap"/g, '$& fill="white" stroke="black"')
			.replace(/class="keyviz-(?:shadow|top|dead-hatch)"/g, '$& fill="none"')
			.replace('<svg ', '<svg aria-hidden="true" focusable="false" ')
	);
}
