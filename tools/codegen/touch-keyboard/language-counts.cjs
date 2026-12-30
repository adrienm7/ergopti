// tools/codegen/touch-keyboard/language-counts.cjs

/**
 * ==============================================================================
 * MODULE: Letters And Words To Arrange
 * DESCRIPTION:
 * What people write, for the arrangements of the boards: the letters three by three
 * from the corpora of the layout analysis, and the words from the dictionaries of
 * the phone. Everyday sentences and messages count the same: a phone writes both.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');

/** The corpora of each language, all of the same weight. */
const CORPORA = {
	fr: ['fr_tatoeba_all', 'fr_88milsms_chat'],
	en: ['en_tatoeba_all', 'en_taskmaster_chat']
};
const FOLDERS = { fr: 'french', en: 'english' };
/** The apostrophe a phone writes, whatever the corpus has. */
const APOSTROPHES = /[’ʼ‘]/g;

/** The three-letter counts of one corpus. */
function corpus(id) {
	const context = vm.createContext({});
	const file = repoPaths.abs('analyzer', '_generated', `corpus_${id}.js`);
	vm.runInContext(
		`${fs.readFileSync(file, 'utf8')};this.table = LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(id)}];`,
		context
	);
	return context.table.trigrams;
}

/**
 * How often three characters follow each other, in small letters.
 * @param {string[]} languages Their codes; each has the same weight.
 * @param {Set<string>} known The characters a board has; the others are left out.
 * @returns {[string, number][]} Each three with its share, the most frequent first.
 */
function trigrams(languages, known) {
	const shares = new Map();
	const files = languages.flatMap((language) =>
		CORPORA[language].map((id) => [id, 1 / languages.length / CORPORA[language].length])
	);
	for (const [id, weight] of files) {
		const kept = Object.entries(corpus(id))
			.map(([text, count]) => [text.toLowerCase().replace(APOSTROPHES, "'"), count])
			.filter(([text]) => [...text].length === 3 && [...text].every((c) => known.has(c)));
		const total = kept.reduce((sum, [, count]) => sum + count, 0);
		for (const [text, count] of kept)
			shares.set(text, (shares.get(text) ?? 0) + (weight * count) / total);
	}
	// The first sort is that of the characters; the second one keeps it between equal shares.
	return [...shares].sort().sort((a, b) => b[1] - a[1]);
}

/** The heads of the parts of a dictionary: the words, then what follows them. */
const WORDS = '\n@words\n';
const PAIRS = '\n@pairs';

/** What a score of the dictionary counts: ten times the logarithm of its share of a billion words. */
const share = (score) => 10 ** (score / 10);

/**
 * The words of a language with their weight.
 * @param {string} language Its code.
 * @returns {[string, number][]} The most frequent first, each weight a share of all of them.
 */
function words(language) {
	const text = fs.readFileSync(
		repoPaths.abs('dictionary.package', 'catalog', 'languages', FOLDERS[language], 'context.txt'),
		'utf8'
	);
	const all = text
		.slice(text.indexOf(WORDS) + WORDS.length, text.indexOf(PAIRS))
		.split('\n')
		.flatMap((line) => {
			const at = line.indexOf(':');
			return line
				.slice(at + 1)
				.split(' ')
				.map((word) => [word, share(Number(line.slice(0, at)))]);
		});
	const total = all.reduce((sum, [, weight]) => sum + weight, 0);
	return all.map(([word, weight]) => [word, weight / total]);
}

module.exports = { trigrams, words };
