// tools/lib/hand-use.cjs

/**
 * ==============================================================================
 * MODULE: Hand Use
 * DESCRIPTION:
 * What decides how often two hands take turns: how the vowels and consonants of
 * a text follow each other, and which of its common words a layout leaves to one
 * hand.
 *
 * FEATURES & RATIONALE:
 * 1. Letters only, case and accents aside: « É » is a vowel like « e ». The same
 *    letter twice is left out, since the finger does not move.
 * 2. The hand comes from the analyzer's own trace of a word, thumbs aside, so an
 *    article and the Comparer agree on who types what.
 * ==============================================================================
 */

'use strict';

const LETTER = /^\p{L}$/u;
const WORD = /^\p{L}+$/u;
/** A letter without its accent, œ and æ counting as the vowels they join. */
const plain = (letter) => letter.toLowerCase().normalize('NFD')[0];
const VOWELS = new Set([...'aeiouyœæ']);
const PERCENT = 100;

/** Whether a letter is a vowel. */
const isVowel = (letter) => VOWELS.has(plain(letter));

/**
 * How the letters of a text follow each other.
 * @param {Record<string, number>} bigrams How often each pair of characters appears.
 * @returns {{mixed: number, vowels: number, consonants: number}} The share of the pairs
 *   of two letters that join a vowel and a consonant, two vowels, or two consonants.
 */
function letterPairs(bigrams) {
	const counts = { mixed: 0, vowels: 0, consonants: 0 };
	for (const [pair, count] of Object.entries(bigrams)) {
		const letters = [...pair];
		if (letters.length !== 2 || !letters.every((letter) => LETTER.test(letter))) continue;
		const [first, second] = letters;
		if (first.toLowerCase() === second.toLowerCase()) continue;
		if (isVowel(first) !== isVowel(second)) counts.mixed += count;
		else counts[isVowel(first) ? 'vowels' : 'consonants'] += count;
	}
	const total = counts.mixed + counts.vowels + counts.consonants;
	if (total === 0) throw new Error('hand use: no pair of letters to count');
	return Object.fromEntries(
		Object.entries(counts).map(([kind, count]) => [kind, (count / total) * PERCENT])
	);
}

/**
 * The words one hand types alone.
 * @param {(word: string) => {finger: string}[]} trace The keys a layout presses for a word.
 * @param {Record<string, number>} words How often each word appears.
 * @param {number} minLength The shortest word that counts.
 * @returns {{share: number, words: string[]}} Their share of the words, and the words
 *   themselves, most frequent first.
 */
function oneHandWords(trace, words, minLength) {
	let total = 0;
	const alone = [];
	for (const [word, count] of Object.entries(words)) {
		if (!WORD.test(word) || [...word].length < minLength) continue;
		total += count;
		const hands = new Set(
			trace(word)
				.map(({ finger }) => finger)
				.filter((finger) => !finger.endsWith('t'))
				.map((finger) => finger[0])
		);
		if (hands.size === 1) alone.push([word, count]);
	}
	if (total === 0) throw new Error('hand use: no word to count');
	return {
		share: (alone.reduce((sum, [, count]) => sum + count, 0) / total) * PERCENT,
		words: alone.sort((a, b) => b[1] - a[1]).map(([word]) => word)
	};
}

module.exports = Object.freeze({ isVowel, letterPairs, oneHandWords });
