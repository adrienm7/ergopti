// tools/lib/language-file-contents.cjs

/**
 * ==============================================================================
 * MODULE: What The Language Files Hold
 * DESCRIPTION:
 * Makes the content of every file the phone keyboards download, from the data of
 * the repository: the words of each language, its hotstrings, the names of the
 * emojis and the layouts. The parts of each kind, and their order, are those of
 * language_files.json. The hotstrings, the names and the layouts are read as the
 * Android build prepares them (make-assets.mjs), so what comes by the network is
 * what an application would carry.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { ALL, join } = require('./language-file-catalog.cjs');
const Words = require('./published-words.cjs');
const repoPaths = require('./repo-paths.cjs');

/** A language's words: its list, its words in context, and those that are never offered. */
function words(language) {
	const { list, context } = Words.wordsOf(language);
	const refused = fs.readFileSync(
		repoPaths.abs(
			'dictionary.package',
			'catalog',
			'languages',
			Words.LANGUAGES[language],
			'never_suggested.txt'
		)
	);
	return [list, context, refused];
}

/** The hotstrings of a language, each line after the family it belongs to; null for a language without any. */
function hotstrings(data, language) {
	const { families } = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue', 'index.json'),
			'utf8'
		)
	);
	const lines = families
		.filter((family) => family.language === language)
		.map(({ id }) => [id, path.join(data, 'hotstrings', `${id}.tsv`)])
		.filter(([, file]) => fs.existsSync(file))
		.flatMap(([id, file]) =>
			fs
				.readFileSync(file, 'utf8')
				.trimEnd()
				.split('\n')
				.map((line) => `${id}\t${line}\n`)
		);
	return lines.length ? [lines.join('')] : null;
}

/**
 * Every content to publish.
 * @param {object} policy language_files.json.
 * @param {string} data What make-assets.mjs wrote for them.
 * @returns {{kind: string, language: string, format: number, content: Buffer}[]}
 */
function contents(policy, data) {
	const read = (...names) => [ALL, names.map((name) => fs.readFileSync(path.join(data, name)))];
	const languages = Object.keys(Words.LANGUAGES);
	const makers = {
		words: () => languages.map((language) => [language, words(language)]),
		hotstrings: () => languages.map((language) => [language, hotstrings(data, language)]),
		'emoji-names': () => [read('emoji-list.txt', 'emoji-names.bin')],
		layouts: () => [read('index.json', 'scores.tsv', 'layouts.txt')]
	};
	return Object.entries(policy.kinds).flatMap(([kind, { format, parts, most_unpacked: most }]) =>
		makers[kind]()
			.filter(([, made]) => made)
			.map(([language, made]) => {
				if (made.length !== parts.length || made.some((part) => part.length === 0))
					throw new Error(`${kind}.${language}: its parts are ${parts.join(', ')}, none empty`);
				const content = join(made);
				if (content.length > most) throw new Error(`${kind}.${language}: more than ${most} bytes`);
				return { kind, language, format, content };
			})
	);
}

module.exports = { contents };
