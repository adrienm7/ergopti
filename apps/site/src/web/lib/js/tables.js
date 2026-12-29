// apps/site/src/web/lib/js/tables.js

/**
 * ==============================================================================
 * MODULE: Titles of the comparison tables
 * DESCRIPTION:
 * Tells the titles that need a wider column. A head that stays in sight must stay
 * low: a long title on a narrow column takes four lines.
 * ==============================================================================
 */

/** From this many characters on, a title takes more than two lines of an ordinary column. */
const LONG_TITLE = 24;

/**
 * Whether the title of a column needs the wider one.
 * @param {string} title The title, in the language of the page.
 * @returns {boolean} True for a long title.
 */
export const isLongTitle = (title) => title.length > LONG_TITLE;
