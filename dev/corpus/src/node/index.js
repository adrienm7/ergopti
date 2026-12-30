// packages/analysis/corpus/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/corpus (frequency tables, the installed entry)
 * DESCRIPTION:
 * How often each word, letter, letter pair and letter triple comes in a
 * language: every table of the catalog with its source, licence and credit, read
 * into one shape. npm receives this entry and the tables; the whole texts stay in
 * the repository, they would more than double its weight.
 *
 * FEATURES & RATIONALE:
 * 1. A table never comes without its licence: the list is the licence register,
 *    kept to the open licences and to the files that are there.
 * 2. Two file formats, one result: a count table gives all four counts, a word
 *    list its words alone.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { CATALOG_DIR, LANGUAGES, REGISTER_PATH } = require('../common/index.js');

/** A register entry of a frequency table: its language and its place below the package. */
const TABLE_KEY = /^catalog\/languages\/([a-z]+)\/frequency\/(.+)\.(json|txt)$/;
/** The licences that let anyone reuse a table with credit. */
const OPEN_LICENCE = /^CC BY(-SA)? \d/;
const COUNT_TABLE = 'ergopti-count-table';

/**
 * @typedef {object} TableInfo
 * @property {string} id What readTable() takes, such as « french/leipzig/fr_news_2024_1M ».
 * @property {string} language One of LANGUAGES.
 * @property {string} title What was counted.
 * @property {string} licence The licence of the table.
 * @property {string} attribution The credit it asks for.
 * @property {string} url Its source.
 * @property {boolean} letters Whether it counts letters, or words alone.
 */

/**
 * @typedef {object} FrequencyTable
 * @property {Record<string, number>} words Word → count, the most frequent first.
 * @property {Record<string, number>} chars Character → count.
 * @property {Record<string, number>} bigrams Two characters in a row → count.
 * @property {Record<string, number>} trigrams Three characters in a row → count.
 */

/** Every shippable table by id, with its file. */
function openTables() {
	const { files } = JSON.parse(fs.readFileSync(REGISTER_PATH, 'utf8'));
	const tables = new Map();
	for (const [key, entry] of Object.entries(files)) {
		const match = TABLE_KEY.exec(key);
		const file = path.join(CATALOG_DIR, '..', key);
		if (!match || !OPEN_LICENCE.test(entry.licence) || !fs.existsSync(file)) continue;
		const [, language, name, extension] = match;
		const { title, licence, attribution, url } = entry;
		const letters = extension === 'json';
		const id = `${language}/${name}`;
		tables.set(id, { file, info: { id, language, title, licence, attribution, url, letters } });
	}
	return tables;
}

/**
 * Lists the frequency tables.
 * @param {string} [language] One of LANGUAGES; every language without it.
 * @returns {TableInfo[]} The tables, with what to credit.
 * @throws {Error} On a language the catalog does not hold.
 */
function listTables(language) {
	if (language !== undefined && !LANGUAGES.includes(language))
		throw new Error(`@ergopti/corpus: unknown language « ${language} » (${LANGUAGES.join(', ')})`);
	return [...openTables().values()]
		.map(({ info }) => info)
		.filter((info) => language === undefined || info.language === language);
}

/**
 * Reads a frequency table.
 * @param {string} id An id of listTables().
 * @returns {FrequencyTable} Its counts; a word list has no letter count.
 * @throws {Error} On an unknown id, or a file of another format.
 */
function readTable(id) {
	const table = openTables().get(id);
	if (!table) throw new Error(`@ergopti/corpus: unknown table « ${id} »; see listTables()`);
	const text = fs.readFileSync(table.file, 'utf8');
	if (!table.info.letters) {
		const lines = text.split('\n').filter(Boolean);
		const words = lines
			.map((line) => line.split(' '))
			.map(([word, count]) => [word, Number(count)]);
		return { words: Object.fromEntries(words), chars: {}, bigrams: {}, trigrams: {} };
	}
	const { format, words, chars, bigrams, trigrams } = JSON.parse(text);
	if (format !== COUNT_TABLE) throw new Error(`@ergopti/corpus: ${id} is no count table`);
	return { words, chars, bigrams, trigrams };
}

module.exports = { LANGUAGES, listTables, readTable };
