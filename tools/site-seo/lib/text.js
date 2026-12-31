// tools/site-seo/lib/text.js

/**
 * ==============================================================================
 * MODULE: Site SEO Text Order
 * DESCRIPTION:
 * The one order of the texts these files list, the same on every machine: a build
 * whose language changes must not move a line of a sitemap or of llms.txt.
 * ==============================================================================
 */

/**
 * Compares two texts by their characters, for a sort.
 * @param {string} a A text.
 * @param {string} b Another one.
 * @returns {number} Below zero when the first comes first, zero when they are the same.
 */
export const compareText = (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b));
