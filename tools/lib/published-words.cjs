// tools/lib/published-words.cjs

/**
 * ==============================================================================
 * MODULE: The Published Words Of Each Language
 * DESCRIPTION:
 * The file of one language that every release publishes beside the apps
 * (« <stem>-android-words-<code>.gz »): the length of its dictionary on a first
 * line, the dictionary without its completions, then its words in context,
 * packed. A step of the release makes it (build-computer-words.cjs) and the computers'
 * drivers download it (codegen-word-downloads.cjs lists its size and SHA-256),
 * so both read the same bytes: one source for both.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const zlib = require('node:zlib');

const repoPaths = require('./repo-paths.cjs');

/** The languages, by code, and the folder of their words in the catalog. */
const LANGUAGES = Object.freeze({
	fr: 'french',
	en: 'english',
	de: 'german',
	es: 'spanish',
	it: 'italian',
	pt: 'portuguese',
	nl: 'dutch'
});

const catalog = (...parts) => repoPaths.abs('dictionary.package', 'catalog', ...parts);

/**
 * A dictionary without its completions, which only the old desktop layer reads.
 * @param {string} dictionary The text of <code>.txt.
 * @returns {string} The same without the section between @completions and @end.
 */
function withoutCompletions(dictionary) {
	const mark = '\n@completions\n';
	const from = dictionary.indexOf(mark);
	const to = dictionary.indexOf('\n@end\n', from);
	if (from < 0 || to < 0) throw new Error('dictionary: its completions were not found');
	return dictionary.slice(0, from + mark.length - 1) + dictionary.slice(to);
}

/**
 * The words of one language, as the phones and the computers read them.
 * @param {string} code fr, en…
 * @returns {{list: Buffer, context: Buffer}} Its dictionary without completions, and its words in context.
 */
function wordsOf(code) {
	const folder = LANGUAGES[code];
	if (!folder) throw new Error(`no published words for « ${code} »`);
	// The words the desktops ship too are with their files; the others stay beside their context.
	const shipped = catalog('common', 'dictionaries', `${code}.txt`);
	const words = fs.existsSync(shipped) ? shipped : catalog('languages', folder, 'words.txt');
	return {
		list: Buffer.from(withoutCompletions(fs.readFileSync(words, 'utf8'))),
		context: fs.readFileSync(catalog('languages', folder, 'context.txt'))
	};
}

/**
 * The packed file of one language.
 * @param {string} code fr, en…
 * @returns {Buffer} Its bytes.
 */
function packedWords(code) {
	const { list, context } = wordsOf(code);
	return zlib.gzipSync(Buffer.concat([Buffer.from(`${list.length}\n`), list, context]), {
		level: zlib.constants.Z_BEST_COMPRESSION
	});
}

/**
 * The name of a language's file in a release.
 * @param {string} stem The products' asset stem.
 * @param {string} code fr, en…
 * @returns {string}
 */
const assetName = (stem, code) => `${stem}-android-words-${code}.gz`;

/** @param {Buffer} bytes @returns {string} Their SHA-256. */
const digestOf = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

module.exports = { LANGUAGES, assetName, digestOf, packedWords, wordsOf };
