// apps/site/src/web/lib/keyboard/referenceLayouts.js

/**
 * ==============================================================================
 * MODULE: Site Reference Layouts
 * DESCRIPTION:
 * The usual layouts the site compares Ergopti with (AZERTY), read from the
 * .keylayout files the repository generates from the layout editor's own table
 * (npm run codegen:reference-keylayouts), and the drawing of a few of their
 * keys.
 *
 * FEATURES & RATIONALE:
 * 1. A page names physical keys, never letters: what each key prints comes
 *    from the layout file.
 * 2. No Svelte or browser dependency, so the server build and a Node gate read
 *    the same file the page fetches.
 * ==============================================================================
 */

import { getGeometry } from '@ergopti/keyviz';
import { SITE_GEOMETRY } from './siteGeometry.js';

/** The key code convention the reference files are generated with. */
export const REFERENCE_CONVENTION = 'iso';

/**
 * The file of a reference layout, under the folder of the generated ones
 * (layouts.reference in manifest/paths.json).
 * @param {string} id - Its id in the layout editor's reference table.
 * @returns {string} A relative path.
 */
export function referenceFile(id) {
	return `${id}.keylayout`;
}

/**
 * The keyviz configuration of an illustration: a few keys of the site's board
 * as their keycaps print them.
 * @param {{name: string, model: object, only: string[], labels: object}} illustration -
 *   model: the layout (parseKeylayout); only: the geometry key ids to show.
 * @returns {{model: object, geometry: object, options: object}}
 * @throws {Error} On no key, a key the board lacks or a key that types no text alone.
 */
export function illustrationOptions({ name, model, only, labels }) {
	const geometry = getGeometry(SITE_GEOMETRY);
	if (only.length === 0) throw new Error(`The illustration ${name} has no key`);
	const codes = new Map(geometry.keys.map((key) => [key.id, key.code]));
	for (const id of only) {
		if (!codes.has(id)) throw new Error(`The illustration ${name} names the unknown key ${id}`);
		if (model.keys[codes.get(id)]?.base?.kind !== 'text')
			throw new Error(`The layout ${name} types no text on ${id}`);
	}
	return {
		model,
		geometry,
		options: { name, labels, slots: ['base', 'shift'], keycap: true, only }
	};
}
