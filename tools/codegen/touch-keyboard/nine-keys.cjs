// tools/codegen/touch-keyboard/nine-keys.cjs

/**
 * ==============================================================================
 * MODULE: Letters On Nine Keys
 * DESCRIPTION:
 * Shares the letters between a few huge keys so that a word is known by its keys
 * alone as often as possible. The keyboard then finds the word with its
 * dictionaries, as a telephone did.
 *
 * FEATURES & RATIONALE:
 * 1. A share is judged on the words of the phone's own dictionaries, each with its
 *    frequency: how often the likeliest word of its keys is the one meant.
 * 2. The words count without their accents: a, à and â are on one key whatever the
 *    share, so « à » and « a » are told apart by the words around, not by the keys.
 * ==============================================================================
 */

'use strict';

const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
const APOSTROPHE = /['’]/g;
const plain = (word) =>
	word
		.toLowerCase()
		.replace(/œ/g, 'oe')
		.replace(/æ/g, 'ae')
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.replace(APOSTROPHE, '');

/** The words without their accents, those spelled alike as one. */
function spellings(words) {
	const all = new Map();
	for (const [word, weight] of words) {
		const text = plain(word);
		if (/^[a-z]+$/.test(text)) all.set(text, (all.get(text) ?? 0) + weight);
	}
	const total = [...all.values()].reduce((sum, weight) => sum + weight, 0);
	return [...all].map(([text, weight]) => [text, weight / total]);
}

/**
 * How often the word meant is among the first words of its keys.
 * @param {string[]} groups The letters of each key.
 * @param {[string, number][]} words The spellings with their share.
 * @param {number} among How many words are looked at.
 * @returns {number} From 0 to 1.
 */
function found(groups, words, among) {
	const keyOf = {};
	groups.forEach((letters, i) => {
		for (const letter of letters) keyOf[letter] = String.fromCharCode(65 + i);
	});
	const byKeys = new Map();
	for (const [text, weight] of words) {
		let keys = '';
		for (const letter of text) keys += keyOf[letter];
		const same = byKeys.get(keys);
		if (same) same.push(weight);
		else byKeys.set(keys, [weight]);
	}
	let sum = 0;
	for (const same of byKeys.values())
		sum += same
			.sort((a, b) => b - a)
			.slice(0, among)
			.reduce((all, weight) => all + weight, 0);
	return sum;
}

/** The words the search reads: the rest changes the third decimal. */
const READ = 6000;

/**
 * The best share that keeps the letters in the order of the alphabet, so that nobody has to learn it: the borders
 * between keys move one or two at a time while the words are better told apart.
 * @param {number} keys How many keys.
 * @param {[string, number][][]} languages The spellings of each language, all of the same weight.
 * @returns {string[]} The letters of each key.
 */
function alphabetical(keys, languages) {
	const read = languages.map((words) => words.slice(0, READ));
	const groupsOf = (borders) =>
		[0, ...borders].map((from, i) => LETTERS.slice(from, borders[i] ?? LETTERS.length));
	const judge = (borders) =>
		read.reduce((sum, words) => sum + found(groupsOf(borders), words, 1), 0) / read.length;
	const valid = (borders) =>
		borders.every((border, i) => border > (borders[i - 1] ?? 0) && border < LETTERS.length);
	let borders = Array.from({ length: keys - 1 }, (_, i) =>
		Math.round(((i + 1) * LETTERS.length) / keys)
	);
	let best = judge(borders);
	const moves = [-2, -1, 1, 2];
	for (let improved = true; improved; ) {
		improved = false;
		const tries = [];
		for (let i = 0; i < borders.length; i++)
			for (const a of moves) {
				tries.push(borders.with(i, borders[i] + a));
				for (let j = i + 1; j < borders.length; j++)
					for (const b of moves)
						tries.push(borders.with(i, borders[i] + a).with(j, borders[j] + b));
			}
		for (const next of tries.filter(valid)) {
			const value = judge(next);
			if (value <= best) continue;
			[best, borders, improved] = [value, next, true];
		}
	}
	return groupsOf(borders);
}

module.exports = { alphabetical, found, plain, spellings };
