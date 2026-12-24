// tools/test/svelte-site/support/site-specifiers.mjs

/**
 * ==============================================================================
 * MODULE: Site Import Specifiers
 * DESCRIPTION:
 * The relative specifiers the site's modules write, which a test double must
 * repeat exactly: they climb inside the site, not inside this repository.
 * ==============================================================================
 */

/**
 * The climbing part of a specifier.
 * @param {number} levels How many folders up.
 * @returns {string}
 */
export const up = (levels) => '../'.repeat(levels);
