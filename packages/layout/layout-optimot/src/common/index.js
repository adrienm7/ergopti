// packages/layout/layout-optimot/src/common/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/layout-optimot
 * DESCRIPTION:
 * Says where the package's one file is and how to read it. The file itself
 * belongs to the layout registry (@ergopti/layouts, catalog); packing copies
 * it beside this module with its licence, so it exists in the published
 * package only.
 * ==============================================================================
 */

/**
 * The version of Optimot the file is, its author's own number.
 * @type {string}
 */
export const LAYOUT_VERSION = '1.8.1';

/**
 * How the file numbers the two keys Apple swaps between keyboards: the key left
 * of 1 is code 10 and the ISO key left of Z code 50.
 * @type {'iso'}
 */
export const KEYCODE_CONVENTION = 'iso';

/**
 * The address of the .keylayout file: read it in Node, fetch it in a page.
 * @type {URL}
 */
export const keylayoutUrl = new URL('../../optimot.keylayout', import.meta.url);
