// tools/lib/settings-search.cjs

/**
 * ==============================================================================
 * MODULE: Phone Settings As Search Entries
 * DESCRIPTION:
 * The settings of the phone keyboards as the search engine reads them, from
 * their catalog: the label and the help, the names of the choices, and what
 * people call each setting (search.json). And the questions written to measure
 * the search.
 *
 * FEATURES & RATIONALE:
 * 1. The proof and the replay of the ports build the same entries, so what is
 *    measured is what is compared.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

const FEATURE = path.join(repoPaths.abs('packages'), 'features', 'touch-keyboard');
const CATALOG = path.join(FEATURE, 'catalog', 'common');
const CLIPBOARD = path.join(
	repoPaths.abs('packages'),
	'services',
	'clipboard',
	'catalog',
	'common'
);
const QUESTIONS = path.join(FEATURE, 'tests', 'common', 'integration', 'settings_search');
/** The language the pages are written in; the others have a file of labels. */
const WRITTEN_IN = 'fr';

const readJson = (...file) => JSON.parse(fs.readFileSync(path.join(...file), 'utf8'));

/** The names of the choices of a setting, « file.list » or a list of these. */
function choicesOf(row) {
	return [row.choices ?? []].flat().flatMap((from) => {
		const [file, list] = from.split('.');
		const folder =
			{ choices: path.join(CATALOG, 'settings'), clipboard: CLIPBOARD }[file] ?? CATALOG;
		return readJson(folder, `${file}.json`)[list].map(({ name }) => String(name));
	});
}

/** Every setting once, with the title of its section. */
function rows() {
	const all = Object.values(readJson(CATALOG, 'settings', 'pages.json').pages).flat();
	const byId = new Map();
	for (const { title, rows: held = [] } of all)
		for (const row of held)
			if (row.id && !byId.has(row.id)) byId.set(row.id, { ...row, section: title });
	return [...byId.values()];
}

/**
 * The settings as entries of a search.
 * @param {string} language « fr » or « en ».
 * @param {{synonyms?: boolean}} [options] synonyms: false leaves out what people call them.
 * @returns {object[]}
 */
function entriesOf(language, { synonyms = true } = {}) {
	const called = readJson(CATALOG, 'settings', 'search.json').rows;
	const labels =
		language === WRITTEN_IN ? null : readJson(CATALOG, 'settings', `${language}.json`).rows;
	return rows().map((row) => {
		const { label, help = '' } = labels ? labels[row.id] : row;
		return {
			id: row.id,
			language,
			title: label,
			description: help,
			section: labels ? '' : row.section,
			keywords: labels ? [] : choicesOf(row),
			synonyms: synonyms ? called[row.id][language] : []
		};
	});
}

/** The languages a phone finds its settings in, that of the pages first. */
const LANGUAGES = [WRITTEN_IN, 'en'];

/** The lines the phones draw outside the shared pages, as entries. */
const othersOf = (language) =>
	Object.entries(readJson(CATALOG, 'settings', 'search.json').others).map(([written, called]) => ({
		title: language === WRITTEN_IN ? written : called.label[language],
		synonyms: called[language]
	}));

/**
 * What the phones carry: a line for each of theirs, its label in each language, then its names in
 * each with « | » between two.
 * @returns {string}
 */
function namesFile() {
	const byLanguage = LANGUAGES.map((language) => [...entriesOf(language), ...othersOf(language)]);
	return byLanguage[0]
		.map((_, at) => {
			const columns = [
				...byLanguage.map((entries) => entries[at].title),
				...byLanguage.map((entries) => entries[at].synonyms.join('|'))
			];
			const split = byLanguage
				.flatMap((entries) => [entries[at].title, ...entries[at].synonyms])
				.find((name) => /[|\t\n]/.test(name));
			if (split) throw new Error(`« ${split} » holds a separator`);
			return `${columns.join('\t')}\n`;
		})
		.join('');
}

/**
 * The questions of a language: those read while tuning, then those kept aside. A phone replays
 * these; the « later » ones came after, for what the search is sure of.
 * @param {string} language
 * @param {string[]} [sets]
 * @returns {{query: string, expect: string[], from: string}[]}
 */
const questions = (language, sets = ['tune', 'held']) =>
	sets.flatMap((set) => readJson(QUESTIONS, `${language}_${set}.json`));

/**
 * The questions for the tests of a phone: a line for each, what is asked, then the labels of
 * the settings that answer it with « | » between two, none when no setting does.
 * @returns {string}
 */
function questionsFile() {
	const labels = new Map(rows().map(({ id, label }) => [id, label]));
	return LANGUAGES.flatMap((language) => questions(language))
		.map(({ query, expect }) => `${query}\t${expect.map((id) => labels.get(id)).join('|')}\n`)
		.join('');
}

module.exports = { FEATURE, entriesOf, namesFile, questions, questionsFile, rows };
