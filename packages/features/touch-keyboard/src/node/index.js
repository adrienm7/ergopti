// packages/features/touch-keyboard/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/touch-keyboard (emojis, the installed entry)
 * DESCRIPTION:
 * Every emoji of Unicode by group, and the search that finds one by a word of
 * seven languages, for a picker or a keyboard. The other data of the phone
 * keyboards (shapes, colors, settings) is JSON, which the package exports as is.
 *
 * FEATURES & RATIONALE:
 * 1. Two files, one list: list.txt gives the emojis and words.txt, in the same
 *    order, what finds them; a line too many in either is refused.
 * 2. Words are compared without accents nor capitals, as they are stored.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const FOLDER = path.join(__dirname, '..', '..', 'catalog', 'common', 'emoji');
/** The languages a search may be written in. */
const LANGUAGES = Object.freeze(['fr', 'en', 'de', 'es', 'it', 'pt', 'nl']);
const GROUP = /^# (.+)$/;
const DEFAULT_LIMIT = 20;
/** What a match is worth: the whole name, a whole word of it, its start, then another word. */
const RANKS = Object.freeze({ name: 0, word: 1, start: 2, other: 3, otherStart: 4 });

/**
 * @typedef {object} Emoji
 * @property {string} emoji The emoji itself.
 * @property {string} group The group of Unicode, in English.
 * @property {string} title Its French name, as one writes it.
 * @property {string[]} tones The same with each skin tone, when it has some.
 * @property {string[]} names Its names in the languages of LANGUAGES, without accents nor capitals;
 *   one that several languages share comes once.
 */

/** @param {string} text @returns {string} Its letters, accents and capitals aside. */
const fold = (text) =>
	text
		.toLowerCase()
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.replace(/œ/g, 'oe')
		.replace(/ß/g, 'ss')
		.trim();

/** @type {{emoji: Emoji, others: string[]}[]|null} */
let kept = null;

/** Reads both files, once. */
function read() {
	if (kept) return kept;
	const lines = (/** @type {string} */ name) =>
		fs.readFileSync(path.join(FOLDER, name), 'utf8').split('\n').filter(Boolean);
	const words = lines('words.txt');
	let group = '';
	const list = [];
	// The first line names the versions.
	for (const line of lines('list.txt').slice(1)) {
		const heading = GROUP.exec(line);
		if (heading) {
			group = heading[1];
			continue;
		}
		const [emoji, title, tones = ''] = line.split('\t');
		const [names, others = ''] = (words[list.length] ?? '').split('|');
		list.push({
			emoji: {
				emoji,
				group,
				title,
				tones: tones.split(' ').filter(Boolean),
				names: names.split(';').filter(Boolean)
			},
			others: others.split(' ')
		});
	}
	if (list.length !== words.length)
		throw new Error('@ergopti/touch-keyboard: the emojis and their words differ in number');
	return (kept = list);
}

/**
 * Lists every emoji, in the order of Unicode.
 * @returns {Emoji[]}
 */
function listEmoji() {
	return read().map(({ emoji }) => emoji);
}

/**
 * How well an emoji answers a word.
 * @param {{emoji: Emoji, others: string[]}} entry
 * @param {string} word Folded.
 * @returns {number} A rank of RANKS, the best first, or Infinity.
 */
function rankOf({ emoji, others }, word) {
	const { names } = emoji;
	const parts = names.flatMap((name) => name.split(/[^\p{L}\p{N}]+/u));
	if (names.includes(word)) return RANKS.name;
	if (parts.includes(word)) return RANKS.word;
	if (names.some((name) => name.startsWith(word))) return RANKS.start;
	if (others.includes(word)) return RANKS.other;
	if ([...parts, ...others].some((part) => part.startsWith(word))) return RANKS.otherStart;
	return Infinity;
}

/**
 * Finds emojis by what they show, in any of the seven languages.
 * @param {string} text One or more words, all of which must match.
 * @param {number} [limit] The most emojis to give, 20 unless told.
 * @returns {Emoji[]} The best first.
 */
function searchEmoji(text, limit = DEFAULT_LIMIT) {
	const whole = fold(text);
	if (!whole) return [];
	const words = whole.split(/\s+/);
	return read()
		.map((entry) => {
			const exact = entry.emoji.names.includes(whole);
			const worst = Math.max(...words.map((word) => rankOf(entry, word)));
			return { emoji: entry.emoji, rank: exact ? RANKS.name : worst };
		})
		.filter(({ rank }) => rank < Infinity)
		.sort((a, b) => a.rank - b.rank)
		.slice(0, limit)
		.map(({ emoji }) => emoji);
}

module.exports = { LANGUAGES, listEmoji, searchEmoji };
