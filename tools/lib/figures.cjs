// tools/lib/figures.cjs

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

/** Three digits after a separator of thousands: a comma in English, a space in French. */
const THOUSANDS = /(?<=\d)[,\s](?=\d{3}(?!\d))/gu;
/** A number, its decimals after a point or a comma. */
const NUMBER = /\d+(?:[.,]\d+)*/g;

/**
 * The numbers of a text.
 * @param {string} text The text.
 * @returns {string[]} Each number once, sorted, decimals after a point.
 */
function figuresOf(text) {
	const numbers = text.replace(THOUSANDS, '').match(NUMBER) ?? [];
	return [...new Set(numbers.map((number) => number.replaceAll(',', '.')))].sort();
}

module.exports = Object.freeze({ figuresOf });
