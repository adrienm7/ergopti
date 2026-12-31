// packages/services/search/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/search (the installed entry)
 * DESCRIPTION:
 * Finds what someone means in a list of entries. Gives the engine of the web
 * views its data: the numbers of tuning.json and the words of the languages.
 *
 * FEATURES & RATIONALE:
 * 1. The engine is the classic scripts a web view loads, run in a function so
 *    they define no global.
 * 2. A language is read when an entry first uses it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const PACKAGE = path.join(__dirname, '..', '..');
const COMMON = path.join(PACKAGE, 'catalog', 'common');
const LANGUAGES = path.join(COMMON, 'languages');
/** The scripts of the engine, in the order a page loads them. */
const SCRIPTS = ['text.js', 'words.js', 'entries.js', 'index.js'];

const readJson = (/** @type {string} */ file) => JSON.parse(fs.readFileSync(file, 'utf8'));

const source = SCRIPTS.map((name) =>
	fs.readFileSync(path.join(PACKAGE, 'src', 'common', name), 'utf8')
).join('\n');
const ENGINE = vm.runInThisContext(`(function () {\n${source}\nreturn SEARCH_ENGINE;\n})`)();

/**
 * The languages the search has words for.
 * @type {readonly string[]}
 */
const languages = Object.freeze(
	fs
		.readdirSync(LANGUAGES)
		.map((name) => path.basename(name, '.json'))
		.sort()
);

/**
 * @typedef {object} Entry
 * @property {string} id What a result names.
 * @property {string} title
 * @property {string} language One of `languages`: the one its texts are written in.
 * @property {string} [description]
 * @property {string[]} [synonyms] Other names and everyday complaints, each a short text.
 * @property {string[]} [keywords] What the entry holds, such as the names of its choices.
 * @property {string} [section]
 */

/**
 * @typedef {object} Reason
 * @property {string} word What was typed, without case nor accents.
 * @property {'word'|'start'|'stem'|'slip'|'synonym'} kind
 * @property {string} field The text of the entry that answers.
 */

/**
 * @typedef {object} Result
 * @property {string} id
 * @property {string} language That of the entry that answers: the highlights are places in its texts.
 * @property {number} score From 0 to 1.
 * @property {boolean} sure False for a « maybe », to be shown as such.
 * @property {Reason[]} reasons
 * @property {{title: number[][], description: number[][]}} highlights The start and the end of each part to highlight.
 */

/**
 * Reads the entries once, for the searches to come.
 * @param {Entry[]} entries
 * @param {{near?: Record<string, string>, tuning?: object}} [options] near: the letters around each
 *   letter of the layout in use, so that a slip onto one of them counts less.
 * @returns {{search: (query: string, options?: {limit?: number}) => Result[]}}
 */
function createIndex(entries, options = {}) {
	const used = [...new Set(entries.map(({ language }) => language))];
	const unknown = used.find((code) => !languages.includes(code));
	if (unknown !== undefined) throw new Error(`search: no data for the language ${unknown}`);
	return ENGINE.create(entries, {
		near: options.near,
		tuning: { ...readJson(path.join(COMMON, 'tuning.json')), ...options.tuning },
		languages: Object.fromEntries(
			used.map((code) => [code, readJson(path.join(LANGUAGES, `${code}.json`))])
		)
	});
}

/**
 * The words of a text as a search compares them: without case, accents nor ligatures.
 * @param {string} text
 * @returns {string[]}
 */
const split = (text) => ENGINE.split(text).map((/** @type {{text: string}} */ word) => word.text);

module.exports = { createIndex, languages, split };
