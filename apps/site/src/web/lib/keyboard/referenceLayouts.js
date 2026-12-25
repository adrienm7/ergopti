// apps/site/src/web/lib/keyboard/referenceLayouts.js

/**
 * ==============================================================================
 * MODULE: Site Reference Layouts
 * DESCRIPTION:
 * The usual layouts the site compares Ergopti with (AZERTY), read from the
 * .keylayout files the repository generates from the layout editor's own table
 * (npm run codegen:reference-keylayouts).
 *
 * FEATURES & RATIONALE:
 * 1. A page names physical keys, never letters: what each key prints comes
 *    from the layout file.
 * 2. No Svelte or browser dependency, so the server build and a Node gate read
 *    the same file the page fetches.
 * ==============================================================================
 */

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
