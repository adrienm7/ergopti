// packages/analysis/corpus/src/common/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/corpus
 * DESCRIPTION:
 * The public entry of @ergopti/corpus: where the corpus data lives inside the
 * package, so a consumer reads it without spelling the folder layout.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: it joins paths below its own folder and reads nothing, so it runs
 *    the same on every platform.
 * 2. One layout: catalog/common/ holds the licence register, the source pins
 *    and the code texts; catalog/languages/<language>/ holds each language's
 *    texts (original/) and frequency lists and count tables
 *    (frequency/<source>/).
 * 3. Fail fast: a language the catalog does not hold is refused.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/** The package's catalog folder. */
const CATALOG_DIR = path.join(__dirname, '..', '..', 'catalog');

/** What every language shares: the register, the source pins and the code texts. */
const COMMON_DIR = path.join(CATALOG_DIR, 'common');

/** One folder per language. */
const LANGUAGES_DIR = path.join(CATALOG_DIR, 'languages');

/** The languages the catalog holds, one folder each under catalog/languages/. */
const LANGUAGES = Object.freeze([
	'dutch',
	'english',
	'french',
	'german',
	'italian',
	'portuguese',
	'spanish'
]);

/**
 * The folder of one language.
 * @param {string} language A name of LANGUAGES.
 * @returns {string} Its absolute folder.
 * @throws {Error} On a language the catalog does not hold.
 */
function languageDir(language) {
	if (!LANGUAGES.includes(language))
		throw new Error(`@ergopti/corpus: unknown language « ${language} » (${LANGUAGES.join(', ')})`);
	return path.join(LANGUAGES_DIR, language);
}

module.exports = Object.freeze({
	CATALOG_DIR,
	COMMON_DIR,
	LANGUAGES_DIR,
	LANGUAGES,
	REGISTER_PATH: path.join(COMMON_DIR, 'register.json'),
	TEXT_SOURCES_PATH: path.join(COMMON_DIR, 'text_sources.json'),
	COUNT_TABLE_SOURCES_PATH: path.join(COMMON_DIR, 'count_table_sources.json'),
	CODE_DIR: path.join(COMMON_DIR, 'code'),
	languageDir
});
