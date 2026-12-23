// tools/lib/hotstring-word-lists.cjs

/**
 * ==============================================================================
 * MODULE: Word Lists Of The Hotstring Conflict Tagger
 * DESCRIPTION:
 * Reads the pinned word lists and answers which words start with, end with or
 * contain a trigger. A list that declares `forms` also holds what is typed
 * around its words: the endings, the contractions and the frequent names no
 * dictionary has (tools/build/tag-hotstring-conflicts.cjs explains their use).
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SOURCES = path.join(ROOT, 'tools', 'data', 'wordlists', 'sources.json');
const WORD_MARKERS = /[%!+]+$/;

/**
 * Folds a text for comparison with a word list.
 * @param {string} text Trigger or word.
 * @returns {string} Lowercased NFC text with typographic apostrophes as '.
 */
function fold(text) {
	// Most words are ASCII; normalising 250,000 of them dominated the run.
	if (/^[\x20-\x7e]*$/.test(text)) return text.toLowerCase();
	return text.normalize('NFC').toLowerCase().replace(/[’ʼ]/g, "'");
}

/**
 * Reads the pinned file of a word list.
 * @param {{path: string, sha256: string}} source List entry.
 * @returns {string} Its text.
 */
function readPinned(source) {
	// A list names its file as a template of the paths manifest ({corpus}/...).
	const bytes = fs.readFileSync(path.join(ROOT, repoPaths.expand(source.path)));
	const digest = crypto.createHash('sha256').update(bytes).digest('hex');
	if (digest !== source.sha256) {
		throw new Error(`${source.path}: SHA-256 ${digest} differs from sources.json`);
	}
	return bytes.toString('utf8');
}

/**
 * Reads a counted list as frequencies.
 * @param {string} text `word count` lines, the most frequent first.
 * @returns {Map<string, number>} Occurrences per million of the list, by folded word.
 */
function perMillion(text) {
	const rows = text
		.split('\n')
		.map((line) => line.trim().split(' '))
		.filter((row) => row.length === 2);
	const total = rows.reduce((sum, row) => sum + Number(row[1]), 0);
	return new Map(rows.map(([word, count]) => [fold(word), (Number(count) / total) * 1e6]));
}

/**
 * Builds the lookups of a set of words.
 * @param {Set<string>} words Folded words.
 * @param {object|undefined} forms The list's `forms`, when it declares some.
 * @returns {{words: Set<string>, sorted: string[], reversed: string[], joined: string}} Lookups.
 */
function lookups(words, forms) {
	const typed = new Set(words);
	for (const word of forms ? [...words, ...forms.words] : []) {
		typed.add(word);
		if (words.has(word)) for (const ending of forms.endings) typed.add(word + ending);
	}
	const sorted = [...typed].sort();
	const reversed = sorted.map((word) => [...word].reverse().join('')).sort();
	// One newline-joined text answers « some word contains » with one native search.
	return { words: typed, sorted, reversed, joined: sorted.join('\n') };
}

/**
 * Reads one word list into the lookups the rule needs.
 * @param {{language: string, path: string, format: string, sha256: string}} source List entry.
 * @returns {{words: Set<string>, sorted: string[], reversed: string[], joined: string}} Lookups.
 *   With `forms`, also dictionary, forms and common (word → per million).
 */
function readWordList(source) {
	const text = readPinned(source);
	const words = new Set();
	for (const raw of text.split('\n')) {
		const line = raw.trim();
		if (!line) continue;
		let word;
		if (source.format === 'words') word = line.replace(WORD_MARKERS, '');
		else if (source.format === 'counted') word = line.split(' ')[0];
		else throw new Error(`${source.path}: unknown format ${source.format}`);
		if (word) words.add(fold(word));
	}
	const list = lookups(words, source.forms);
	if (source.format === 'counted') list.frequency = perMillion(text);
	if (source.forms) {
		const ranked = [...perMillion(readPinned(source.forms.common))].slice(
			0,
			source.forms.common.top
		);
		list.dictionary = words;
		list.forms = source.forms;
		list.common = new Map(ranked.filter(([word]) => !list.words.has(word)));
	}
	return list;
}

/**
 * The same list without the words where a mask fires instead of the entry.
 * @param {object} list Lookups as readWordList returns them.
 * @param {{trigger: string, word: boolean}[]} masks Folded triggers whose output
 *   is themselves, and whether each fires at a word start only.
 * @returns {object} Lookups.
 */
function withoutMasked(list, masks) {
	const masked = (word) =>
		masks.some((mask) => (mask.word ? word.startsWith(mask.trigger) : word.includes(mask.trigger)));
	return { ...list, ...lookups(new Set(list.sorted.filter((word) => !masked(word)))) };
}

/**
 * The word list of one language, as sources.json pins it.
 * @param {string} language Locale code.
 * @returns {object} Lookups as readWordList returns them.
 * @throws {Error} When no list is declared for the language.
 */
function wordList(language) {
	const { lists } = JSON.parse(fs.readFileSync(SOURCES, 'utf8'));
	const source = lists.find((entry) => entry.language === language);
	if (!source) throw new Error(`sources.json: no word list for ${language}`);
	return readWordList(source);
}

module.exports = { SOURCES, fold, lookups, readWordList, withoutMasked, wordList };
