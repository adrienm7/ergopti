// packages/features/dictionary/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/dictionary (word lists, the installed entry)
 * DESCRIPTION:
 * The word lists of the application read in Node: whether a word exists, how
 * frequent it is, its accents, the words that start like it and those that
 * usually follow others. npm receives this entry and the data; the engines that
 * correct what is typed stay the drivers' own.
 *
 * FEATURES & RATIONALE:
 * 1. The build's records say which languages there are, so a language added to
 *    the data is offered here with no change.
 * 2. A list never comes without its license and its credit.
 * 3. A file is read when it is first needed: a language weighs 3 to 6 MB.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.join(__dirname, '..', '..');
/** What the records write for this package's folder. */
const PACKAGE_ID = '{dictionary.package}/';
/** The records of the build: the lists the computers read, then those of the phones alone. */
const WORD_RECORDS = [
	'catalog/common/dictionaries/sources.json',
	'catalog/languages/words_sources.json'
];
const CONTEXT_RECORDS = 'catalog/languages/context_sources.json';
/** The base in which a context file names a word by its place. */
const PLACE_BASE = 36;
/** The sign a context file gives to the start of a sentence. */
const SENTENCE_START = '^';
const DEFAULT_LIMIT = 5;

/**
 * @typedef {object} LanguageInfo
 * @property {string} code Its locale, such as « fr ».
 * @property {string} title What the word list is made of.
 * @property {number} words How many words it holds.
 * @property {string} license The SPDX license of the data.
 * @property {string} credit The credit to give for the word list.
 * @property {string} contextCredit The credit to give for the words in context.
 */

/**
 * @typedef {object} Dictionary
 * @property {LanguageInfo} info
 * @property {(word: string) => boolean} has Whether the word exists, capitals aside. The English
 *   list has no word of one letter.
 * @property {(word: string) => number} frequency Its Zipf value, from 0 (rare or unknown) to
 *   about 7.5: 3 is one word in a million, 6 one in a thousand.
 * @property {(word: string) => string[]} accents The words that read like it once their accents
 *   are gone, the most frequent first.
 * @property {(start: string, limit?: number) => string[]} complete The most frequent words that
 *   start so, accents aside.
 * @property {(before: string[], limit?: number) => string[]} next The words that usually follow
 *   the last one or two, capitals aside; an empty list is the start of a sentence.
 */

/** @param {string} file @returns {any} A JSON file of the package. */
const readJson = (file) => JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8'));

/** @param {string} owned @returns {string} The path of a record, below the package. */
function below(owned) {
	if (!owned.startsWith(PACKAGE_ID)) throw new Error(`@ergopti/dictionary: ${owned} is elsewhere`);
	return owned.slice(PACKAGE_ID.length);
}

/** @param {string} word @returns {string} Its lower case letters, accents and ligatures undone. */
const fold = (word) =>
	word
		.toLowerCase()
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.replace(/œ/g, 'oe')
		.replace(/æ/g, 'ae')
		.replace(/ß/g, 'ss');

/** @param {string} word @returns {string} A word as the context files write it. */
const asContext = (word) => word.toLowerCase().replace(/'/g, '’');

/**
 * Splits a data file into its sections.
 * @param {string} file Its path below the package.
 * @returns {Record<string, string[]>} Section name to its lines.
 */
function readSections(file) {
	/** @type {Record<string, string[]>} */
	const sections = {};
	/** @type {string[]} */
	let lines = [];
	for (const line of fs.readFileSync(path.join(ROOT, file), 'utf8').split('\n')) {
		const name = /^@([a-z]+)$/.exec(line);
		if (name) sections[name[1]] = lines = [];
		else if (line) lines.push(line);
	}
	return sections;
}

/** Every language with its record and its files. */
function languages() {
	const contexts = new Map(
		readJson(CONTEXT_RECORDS).languages.map((/** @type {any} */ record) => [
			record.language,
			record
		])
	);
	return WORD_RECORDS.filter((file) => fs.existsSync(path.join(ROOT, file)))
		.flatMap((file) => readJson(file).dictionaries)
		.map((/** @type {any} */ record) => {
			const context = contexts.get(record.language);
			if (!context) throw new Error(`@ergopti/dictionary: no context for ${record.language}`);
			return {
				/** @type {LanguageInfo} */
				info: {
					code: record.language,
					title: record.title,
					words: record.output.words,
					license: record.spdx,
					credit: record.attribution,
					contextCredit: context.attribution
				},
				words: below(record.path),
				context: below(context.context.path),
				refused: below(context.never_suggested)
			};
		});
}

/** @template T @param {() => T} read @returns {() => T} The same, read once. */
function once(read) {
	/** @type {{value: T}|null} */
	let kept = null;
	return () => (kept ??= { value: read() }).value;
}

/** @param {string} file @returns {{all: Set<string>, frequent: Map<string, number>, byFolded: Map<string, string[]>}} */
function readWords(file) {
	const { frequent: ranks, lexicon } = readSections(file);
	/** @type {Map<string, number>} */
	const frequent = new Map();
	for (const line of ranks) {
		const [zipf10, words] = line.split('\t');
		for (const word of words.split(' ')) frequent.set(word, Number(zipf10) / 10);
	}
	const all = new Set(lexicon.flatMap((line) => line.split('\t')[1].split(' ')));
	/** @type {Map<string, string[]>} */
	const byFolded = new Map();
	for (const word of all) {
		const folded = fold(word);
		const same = byFolded.get(folded);
		if (same) same.push(word);
		else byFolded.set(folded, [word]);
	}
	return { all, frequent, byFolded };
}

/** @param {string} file @returns {{first: string[], after: Map<string, string>}} */
function readContext(file) {
	const { words, pairs, triples } = readSections(file);
	const after = new Map(
		[...pairs, ...triples].map((line) => /** @type {[string, string]} */ (line.split('\t')))
	);
	return { first: words.flatMap((line) => line.slice(line.indexOf(':') + 1).split(' ')), after };
}

/**
 * Lists the languages.
 * @returns {LanguageInfo[]} Each with its license and the credit to give.
 */
function listLanguages() {
	return languages().map(({ info }) => info);
}

/**
 * Opens the word list of a language.
 * @param {string} code A code of listLanguages().
 * @returns {Dictionary}
 * @throws {Error} On an unknown language.
 */
function openDictionary(code) {
	const found = languages().find(({ info }) => info.code === code);
	if (!found) throw new Error(`@ergopti/dictionary: unknown language « ${code} »`);
	const words = once(() => readWords(found.words));
	const context = once(() => readContext(found.context));
	const refused = once(() => {
		const lines = fs.readFileSync(path.join(ROOT, found.refused), 'utf8').split('\n');
		return new Set(lines.filter((line) => line && !line.startsWith('#')));
	});
	const frequency = (/** @type {string} */ word) => words().frequent.get(word.toLowerCase()) ?? 0;
	const offered = (/** @type {string} */ word) => !refused().has(word.toLowerCase());
	return {
		info: found.info,
		has: (word) => words().all.has(word.toLowerCase()),
		frequency,
		accents: (word) =>
			[...(words().byFolded.get(fold(word)) ?? [])].sort((a, b) => frequency(b) - frequency(a)),
		complete(start, limit = DEFAULT_LIMIT) {
			const folded = fold(start);
			const found = [];
			// The map is in order of frequency, so the first ones are the answer.
			for (const word of words().frequent.keys()) {
				if (found.length >= limit) break;
				if (fold(word).startsWith(folded) && offered(word)) found.push(word);
			}
			return found;
		},
		next(before, limit = DEFAULT_LIMIT) {
			const { first, after } = context();
			const last = [SENTENCE_START, ...before.map(asContext)].slice(-2);
			const found = new Set();
			for (const key of last.length > 1 ? [last.join(' '), last[1]] : last)
				for (const group of after.get(key)?.split(';') ?? [])
					for (const place of group.slice(group.indexOf(':') + 1).split(' ')) {
						const word = first[parseInt(place, PLACE_BASE)];
						if (offered(word)) found.add(word);
					}
			return [...found].slice(0, limit);
		}
	};
}

module.exports = { listLanguages, openDictionary };
