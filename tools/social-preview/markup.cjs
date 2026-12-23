// tools/social-preview/markup.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Markup
 * DESCRIPTION:
 * The small pieces the social preview's page, board and README share: escaped
 * text and lengths.
 * ==============================================================================
 */

'use strict';

const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };

/** A text as HTML shows it. */
const escape = (text) => String(text).replace(/[&<>"]/g, (char) => ESCAPES[char]);

/** A length in rem of 16 pixels, without float noise. */
const rem = (pixels) => `${Number((pixels / 16).toFixed(5))}rem`;

module.exports = { escape, rem };
