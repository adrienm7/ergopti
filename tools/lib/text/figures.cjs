// tools/lib/text/figures.cjs

/**
 * ==============================================================================
 * MODULE: Figures of a Text
 * DESCRIPTION:
 * The numbers a text says, in one form whatever its language, so a gate can
 * hold a translation to the figures of its original: « 2,500 » in English is
 * « 2 500 » in French, and « 4.99 » is « 4,99 ».
 * ==============================================================================
 */

'use strict';

/** What sets the thousands apart in each language, before three digits. */
const THOUSANDS = Object.freeze({
	en: /(?<=\d),(?=\d{3}(?!\d))/gu,
	fr: /(?<=\d)\s(?=\d{3}(?!\d))/gu
});
/** A number, its decimals after a point or a comma. */
const NUMBER = /\d+(?:[.,]\d+)*/g;

/**
 * The numbers of a text.
 * @param {string} text The text.
 * @param {'en'|'fr'} [language] Its language: a comma comes before the decimals in French.
 * @returns {string[]} Each number once, sorted, decimals after a point.
 */
function figuresOf(text, language = 'en') {
	const numbers = text.replace(THOUSANDS[language], '').match(NUMBER) ?? [];
	return [...new Set(numbers.map((number) => number.replaceAll(',', '.')))].sort();
}

module.exports = Object.freeze({ figuresOf });
