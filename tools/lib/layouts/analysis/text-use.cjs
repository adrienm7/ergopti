// tools/lib/layouts/analysis/text-use.cjs

/**
 * ==============================================================================
 * MODULE: Text Use
 * DESCRIPTION:
 * Two things a table of counts says about a text: how much of it its most common
 * words make up, and how often a capital letter follows another one.
 *
 * FEATURES & RATIONALE:
 * 1. A word is what stands between two spaces, so the share is taken over the
 *    spaces: the table lists the first words only, and their sum is not the text.
 * ==============================================================================
 */

'use strict';

const PERCENT = 100;
const CAPITAL = /^\p{Lu}$/u;

/**
 * The share of a text its most common words make up.
 * @param {Record<string, number>} words How often each of the common words appears.
 * @param {number} total How many words the text has.
 * @param {number} count How many of the first words to take.
 * @returns {number} The share, in percent.
 */
function commonWords(words, total, count) {
	const first = Object.values(words)
		.sort((a, b) => b - a)
		.slice(0, count);
	if (first.length < count) throw new Error(`text use: the table has fewer than ${count} words`);
	return (first.reduce((sum, times) => sum + times, 0) / total) * PERCENT;
}

/**
 * The capital letters of a text.
 * @param {Record<string, number>} chars How often each character appears.
 * @param {Record<string, number>} bigrams How often each pair of characters appears.
 * @returns {{share: number, after_capital: number}} Their share of the characters, and the share
 *   of them that follow another capital, in percent.
 */
function capitals(chars, bigrams) {
	let all = 0;
	let capital = 0;
	for (const [char, times] of Object.entries(chars)) {
		all += times;
		if (CAPITAL.test(char)) capital += times;
	}
	if (capital === 0) throw new Error('text use: the text has no capital letter');
	let paired = 0;
	for (const [pair, times] of Object.entries(bigrams))
		if ([...pair].every((char) => CAPITAL.test(char))) paired += times;
	return { share: (capital / all) * PERCENT, after_capital: (paired / capital) * PERCENT };
}

module.exports = Object.freeze({ capitals, commonWords });
