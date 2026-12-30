// tools/lib/american-english.cjs

/**
 * ==============================================================================
 * MODULE: American English
 * DESCRIPTION:
 * Turns the word list ({tools.lint}/american-english.toml) into the American form
 * of an English text: finds the British forms of a stretch of prose and gives
 * the word that replaces each, in the same letter case.
 *
 * FEATURES & RATIONALE:
 * 1. One list: the check, its rewriting and every test read this module.
 * 2. Words of a sentence only. A name written in a text (`colour_scheme`,
 *    `nav.colour`, `Colour()`, `--colour`, `centre-line-width`) is an identifier
 *    even outside backquotes: renaming it in the text alone would make the text
 *    wrong.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');

const WORD_LIST = path.resolve(__dirname, '../lint/american-english.toml');

/**
 * The British to American pairs of a word list, every ending derived.
 * @param {object} list The parsed word list.
 * @returns {Map<string, string>} Lower case, single words.
 * @throws {Error} When two entries disagree on one word, or one changes nothing.
 */
function buildPairs(list) {
	const pairs = new Map();
	const add = (british, american) => {
		if (british === american) throw new Error(`american-english: "${british}" changes nothing`);
		if (pairs.has(british) && pairs.get(british) !== american)
			throw new Error(`american-english: "${british}" has two American forms`);
		pairs.set(british, american);
	};
	const withPrefixes = (british, american) => {
		for (const prefix of list.prefixes) add(prefix + british, prefix + american);
	};
	for (const { british, american, stems, endings } of Object.values(list.families))
		for (const stem of stems)
			for (const ending of endings) withPrefixes(stem + british + ending, stem + american + ending);
	for (const [british, american] of Object.entries(list.words)) withPrefixes(british, american);
	return pairs;
}

const list = parse(fs.readFileSync(WORD_LIST, 'utf8'));
const pairs = buildPairs(list);
const phrases = new Map(Object.entries(list.phrases));
const wordsForUsers = new Map(Object.entries(list.words_for_users));

/** The replacement in the letter case of what it replaces. */
function inCaseOf(original, replacement) {
	if (original === original.toUpperCase()) return replacement.toUpperCase();
	if (original[0] === original[0].toUpperCase())
		return replacement[0].toUpperCase() + replacement.slice(1);
	return replacement;
}

// What makes a word part of a name: a sign glued to it, another letter case
// inside it, or a path around it. A period or a colon that ends it does not.
const NAME_BEFORE = /[\w$@#/\\.~=%&{]$/;
const NAME_AFTER = /^(?:[\w$@#/\\(=~}]|\[|[.:][\w/\\])/;
const WORD = /[A-Za-z]+/g;
const CHAIN_BEFORE = /[\w.$@#/\\:-]*-$/;
const CHAIN_AFTER = /^-[\w.$@#/\\:-]*/;

/**
 * Whether the hyphens around a word make a name of it: « colour-blind » is
 * prose, « --colour », « card-colour-2 » and « site-colour-tokens » are names.
 */
function isInName(before, word, after) {
	const left = before.match(CHAIN_BEFORE)?.[0] ?? '';
	const right = after.match(CHAIN_AFTER)?.[0] ?? '';
	const chain = left + word + right;
	if (chain === word) return false;
	return !/^[A-Za-z]+-[A-Za-z]+[.:]?$/.test(chain);
}

/**
 * The British forms of a stretch of English prose.
 * @param {string} text
 * @param {boolean} forUsers Whether a user reads it: a few forms are left to the code.
 * @returns {Array<{index: number, british: string, american: string}>}
 */
function findBritish(text, forUsers) {
	const found = [];
	for (const match of text.matchAll(WORD)) {
		const word = match[0];
		const key = word.toLowerCase();
		const american = pairs.get(key) ?? (forUsers ? wordsForUsers.get(key) : undefined);
		if (american === undefined) continue;
		const before = text.slice(Math.max(0, match.index - 80), match.index);
		const after = text.slice(match.index + word.length, match.index + word.length + 80);
		if (/[a-z][A-Z]/.test(word)) continue;
		if (NAME_BEFORE.test(before) || NAME_AFTER.test(after) || isInName(before, word, after))
			continue;
		found.push({ index: match.index, british: word, american: inCaseOf(word, american) });
	}
	for (const [british, american] of phrases)
		for (const match of text.matchAll(new RegExp(`\\b${british.replace(/ /g, '\\s')}\\b`, 'gi'))) {
			// The words of a phrase may stand on two lines, which stay as they are.
			const blanks = match[0].match(/\s/g) ?? [];
			let blank = 0;
			const replacement = american.replace(/ /g, () => blanks[blank++] ?? ' ');
			found.push({
				index: match.index,
				british: match[0],
				american: inCaseOf(match[0], replacement)
			});
		}
	found.sort((a, b) => a.index - b.index);
	// Two phrases may share a word: the first one corrects it.
	return found.filter(
		({ index }, i) => i === 0 || index >= found[i - 1].index + found[i - 1].british.length
	);
}

/**
 * Whether a text holds a listed word anywhere: a quick look before its language
 * and its grammar are read.
 * @param {string} text
 */
function mayHoldBritish(text) {
	for (const [word] of text.matchAll(WORD)) {
		const key = word.toLowerCase();
		if (pairs.has(key) || wordsForUsers.has(key)) return true;
	}
	// The words of a phrase may stand on two lines.
	const line = text.toLowerCase().replace(/\s/g, ' ');
	return [...phrases.keys()].some((phrase) => line.includes(phrase));
}

module.exports = { buildPairs, findBritish, list, mayHoldBritish, pairs };
