// tools/lib/layouts/analysis/hand-use.cjs

/**
 * ==============================================================================
 * MODULE: Hand Use
 * DESCRIPTION:
 * What decides how often two hands take turns: how the vowels and consonants of
 * a text follow each other, and which of its common words a layout leaves to one
 * hand; how many of a layout's rolls ask for no awkward move, and how often the
 * pinkies find their letter under them.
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

/** The moves that make a roll of two fingers awkward, as the analyzer names them. */
const AWKWARD = Object.freeze(['row_jump', 'scissors', 'half_scissors', 'lsb', 'pinky_ring']);
const ROLLS = Object.freeze(['roll_in', 'roll_out']);

/**
 * The rolls of a layout, and those that stay flat: on one row, without a stretch nor the
 * pinky and ring fingers together.
 * @param {{share: number, events: string[]}[]} pairs The pairs of keys, their share in percent.
 * @returns {{all: number, flat: number}} Their shares of the pairs of keys.
 */
function rolls(pairs) {
	const has = (names) => (pair) => pair.events.some((event) => names.includes(event));
	const sum = (list) => list.reduce((total, { share }) => total + share, 0);
	const rolled = pairs.filter(has(ROLLS));
	return { all: sum(rolled), flat: sum(rolled.filter((pair) => !has(AWKWARD)(pair))) };
}

/**
 * How often the pinkies type without leaving the key they rest on, for the characters
 * themselves: the Shift they hold is counted with the modifiers, not here.
 * @param {(char: string) => {finger: string, code: string}[]} trace The keys of a character,
 *   none when the layout lacks it.
 * @param {Record<string, number>} chars How often each character appears.
 * @param {string[]} resting The keys the pinkies rest on.
 * @returns {number} The share of their presses, in percent.
 */
function pinkyAtRest(trace, chars, resting) {
	let total = 0;
	let still = 0;
	for (const [char, count] of Object.entries(chars))
		for (const { finger, code } of trace(char)) {
			if (!finger.endsWith('p')) continue;
			total += count;
			if (resting.includes(code)) still += count;
		}
	if (total === 0) throw new Error('hand use: the pinkies type nothing');
	return (still / total) * PERCENT;
}

module.exports = Object.freeze({ isVowel, letterPairs, oneHandWords, pinkyAtRest, rolls });
