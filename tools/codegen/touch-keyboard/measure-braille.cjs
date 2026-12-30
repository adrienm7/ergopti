// tools/codegen/touch-keyboard/measure-braille.cjs

/**
 * ==============================================================================
 * MODULE: Measure Of The Contracted Braille
 * DESCRIPTION:
 * Writes the words of a dictionary in contracted braille, has braille-words.cjs read
 * them, and counts those that come back: each word once, and each as often as people
 * write it.
 *
 * FEATURES & RATIONALE:
 * 1. A word is written with the fewest cells its rules allow. The manuals sometimes ask
 *    for more, within syllables: those spellings hold fewer groups, so fewer doubts.
 * 2. Punctuation and capitals are not measured here: braille-cases.cjs has some.
 *
 * USAGE:  node measure-braille.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { BrailleWords, FILES } = require('./braille-words.cjs');

const CATALOG = repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common');
const DICTIONARIES = repoPaths.abs('dictionary.package', 'catalog', 'common', 'dictionaries');
/** What a word no text shows weighs, in tenths of the logarithm of a frequency, like the others. */
const RARE = 1;

const codeOf = (id) => JSON.parse(fs.readFileSync(path.join(CATALOG, `${FILES[id]}.json`), 'utf8'));

/** The words of a language and how likely each one is. */
function wordsOf(language) {
	const words = new Map();
	let section = '';
	const text = fs.readFileSync(path.join(DICTIONARIES, `${language}.txt`), 'utf8');
	for (const line of text.split('\n')) {
		if (line.startsWith('@')) section = line;
		const [first, listed] = line.split('\t');
		if (listed === undefined || !['@frequent', '@lexicon'].includes(section)) continue;
		for (const word of listed.split(' '))
			if (!words.has(word)) words.set(word, section === '@frequent' ? Number(first) : RARE);
	}
	return words;
}

/** Writes words in the cells of a code. */
class Writer {
	constructor(reader) {
		this.reader = reader;
		const { base, code } = reader;
		this.letters = new Map([...base.pairs, ...base.letters].map(({ text, dots }) => [text, dots]));
		// The first cells listed for a word are its usual ones.
		this.signs = new Map([...code.words].reverse().map(({ text, dots }) => [text, dots]));
		this.groups = [...reader.groups.values()].flat();
		this.prefixes = this.groups.filter(({ dots }) => code.prefixes.includes(dots));
	}

	/** @returns {?string[]} The dots of each cell; null when the code has no such letter. */
	write(word) {
		const sign = this.signs.get(word) ?? this.ended(word);
		if (sign !== undefined) return sign.split(' ');
		const best = Array(word.length + 1).fill(null);
		best[word.length] = [];
		for (let at = word.length - 1; at >= 0; at--) {
			const letter = this.letters.get(word[at]);
			if (letter !== undefined && best[at + 1] !== null)
				best[at] = [...letter.split(' '), ...best[at + 1]];
			for (const group of this.groups) {
				const rest = word.slice(at + group.text.length);
				const after = best[at + group.text.length];
				if (
					!word.startsWith(group.text, at) ||
					!after ||
					!this.fits(group, word.slice(0, at), rest)
				)
					continue;
				if (best[at] === null || group.cells.length + after.length <= best[at].length)
					best[at] = [...group.cells, ...after];
			}
		}
		return best[0];
	}

	fits(group, before, after) {
		const prefix = this.prefixes.find(({ text }) => text === before);
		const cells = prefix ? [prefix.dots] : ['', ''];
		return this.reader.stands(group, cells, before === '' ? 0 : cells.length, after);
	}

	ended(word) {
		for (const { dots, after, text } of this.reader.code.endings) {
			const sign = word.endsWith(text)
				? this.signs.get(word.slice(0, word.length - text.length) + after)
				: undefined;
			if (sign?.includes(' ')) return `${sign} ${dots}`;
		}
		return undefined;
	}
}

/**
 * @param {string} language `fr` or `en`.
 * @param {number} least The words less likely are left out.
 * @returns {{words: number, read: number, used: number, cells: number}} The share of the words read right, once each
 *     then by use, and the cells a letter takes.
 */
function measure(language, least = 0) {
	const words = wordsOf(language);
	const reader = new BrailleWords(
		codeOf(language),
		codeOf(`${language}_contracted`),
		(word) => words.get(word) ?? 0
	);
	const writer = new Writer(reader);
	const total = { words: 0, read: 0, use: 0, used: 0, cells: 0, letters: 0 };
	for (const [word, likely] of words) {
		const cells = likely < least ? null : writer.write(word);
		if (cells === null) continue;
		const use = 10 ** (likely / 10);
		const isRight = reader.read(cells) === word;
		total.words++;
		total.use += use;
		total.read += isRight ? 1 : 0;
		total.used += isRight ? use : 0;
		total.cells += use * cells.length;
		total.letters += use * word.length;
	}
	return {
		words: total.words,
		read: total.read / total.words,
		used: total.used / total.use,
		cells: total.cells / total.letters
	};
}

if (require.main === module)
	for (const language of ['fr', 'en']) {
		const { words, read, used, cells } = measure(language);
		const percent = (share) => `${(100 * share).toFixed(2)} %`;
		console.log(
			`${language}: ${words} words, ${percent(read)} read right, ${percent(used)} by use; ${cells.toFixed(2)} cells a letter`
		);
	}

module.exports = Object.freeze({ codeOf, measure });
