// tools/lib/published-words.cjs

/**
 * ==============================================================================
 * MODULE: The Published Words Of Each Language
 * DESCRIPTION:
 * The file of one language that every release publishes beside the apps
 * (« <stem>-android-words-<code>.gz »): the length of its dictionary on a first
 * line, the dictionary without its completions, then its words in context,
 * packed. The Android build uploads it (make-assets.mjs) and the computers'
 * drivers download it (codegen-word-downloads.cjs lists its size and SHA-256),
 * so both read the same bytes: one source for both. Beside it, the next-word
 * model of a language that has one (« <stem>-next-word-<code>.bin »), as the
 * trainer wrote it: a download of its own, which no app carries.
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
 * The packed file of one language.
 * @param {string} code fr, en…
 * @returns {Buffer} Its bytes.
 */
function packedWords(code) {
	const folder = LANGUAGES[code];
	if (!folder) throw new Error(`no published words for « ${code} »`);
	// The words the desktops ship too are with their files; the others stay beside their context.
	const shipped = catalog('common', 'dictionaries', `${code}.txt`);
	const words = fs.existsSync(shipped) ? shipped : catalog('languages', folder, 'words.txt');
	const list = Buffer.from(withoutCompletions(fs.readFileSync(words, 'utf8')));
	const context = fs.readFileSync(catalog('languages', folder, 'context.txt'));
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

/**
 * The name of a language's next-word model in a release.
 * @param {string} stem The products' asset stem.
 * @param {string} code fr, en…
 * @returns {string}
 */
const modelAssetName = (stem, code) => `${stem}-next-word-${code}.bin`;

/**
 * The next-word model of one language, as train-next-word.py wrote it, or null when it has none.
 * @param {string} code fr, en…
 * @returns {Buffer|null}
 */
function nextWordModel(code) {
	const folder = LANGUAGES[code];
	if (!folder) throw new Error(`no published words for « ${code} »`);
	const file = catalog('languages', folder, 'next_word.bin');
	return fs.existsSync(file) ? fs.readFileSync(file) : null;
}

/** @param {Buffer} bytes @returns {string} Their SHA-256. */
const digestOf = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

module.exports = { LANGUAGES, assetName, digestOf, modelAssetName, nextWordModel, packedWords };
