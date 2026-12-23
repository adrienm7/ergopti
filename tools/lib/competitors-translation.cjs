// tools/lib/competitors-translation.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Translation
 * DESCRIPTION:
 * The other languages of the sentences the website shows of competitors.json.
 * Each module holds them beside its file, in competitors.<language>.json, as
 * the English sentence and its translation.
 *
 * FEATURES & RATIONALE:
 * 1. The English sentence is the key: change it, and its translation is
 *    missing under the new text and unused under the old one. Both are
 *    refused, so a translation never goes stale unseen.
 * 2. A translation says the same figures as its sentence, whatever the way
 *    its language writes them. French addresses nobody, like the rest of the site.
 * 3. Two modules that share a sentence translate it alike.
 * 4. Pure core: translate() takes the parsed files, so the gate's self-tests
 *    plant broken ones without touching the tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');
const competitors = require('./competitors.cjs');
const { figuresOf } = require('./figures.cjs');
const { addressedWords } = require('./french-voice.cjs');

/** The languages the website adds to English. */
const LANGUAGES = Object.freeze(['fr']);

/** The module whose products the website does not compare: it judges web sites. */
const NOT_SHOWN = 'site';

/** A version followed by a remark in words: « Kanata v1.13.0 (git tag) ». */
const VERSION_REMARK = /^(.*\d\S*) \(([a-z ]+)\)$/;

/** The words that make a version a sentence rather than a name and a number. */
const VERSION_WORDS = /\b(?:no|not|version|tag|beta)\b/;

/** The part of a version to translate, null for a name and a number alone. */
function versionText(version) {
	const remark = VERSION_REMARK.exec(version);
	if (remark) return remark[2];
	return VERSION_WORDS.test(version) ? version : null;
}

/**
 * The file of one module's translations.
 * @param {string} dir The module folder.
 * @param {string} language A code of LANGUAGES.
 * @returns {string} Its repository-relative path.
 */
function translationFile(dir, language) {
	return `${dir}/competitors.${language}.json`;
}

/**
 * The sentences the website shows, by the module that holds them.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed files.
 * @returns {Map<string, Set<string>>} The sentences by module folder.
 */
function shownTexts(files) {
	const products = competitors.products(files);
	const shown = new Map();
	for (const { dir, module, file } of files) {
		const texts = new Set();
		shown.set(dir, texts);
		if (module === NOT_SHOWN) continue;
		// The website groups its comparisons by category: a product without one has no page.
		for (const entry of file.competitors.filter(({ id }) => products.get(id).category)) {
			const { price, version = '' } = entry.product ?? {};
			const said = [price, versionText(version), entry.summary, ...entry.better];
			for (const text of [...said, ...entry.differences]) if (text) texts.add(text);
		}
	}
	return shown;
}

/** The problems of one translated sentence. */
function sentenceProblems(text, translation) {
	if (typeof translation !== 'string' || translation.trim() === '') return ['is empty'];
	const [addressed] = addressedWords(translation);
	if (addressed) return [`addresses the reader (« ${addressed} »)`];
	const [said, translated] = [figuresOf(text), figuresOf(translation, 'fr')].map((words) =>
		words.join(' ')
	);
	return said === translated ? [] : [`says « ${translated} » where the English says « ${said} »`];
}

/** The problems of one module's translations against the sentences it shows. */
function moduleProblems(texts, translations) {
	return [
		...[...texts].filter((text) => !translations.has(text)).map((text) => `« ${text} » is missing`),
		...[...translations.keys()]
			.filter((text) => !texts.has(text))
			.map((text) => `« ${text} » translates nothing the site shows`),
		...[...translations].flatMap(([text, translation]) =>
			sentenceProblems(text, translation).map((problem) => `« ${text} » ${problem}`)
		)
	];
}

/** Every version the website shows, as the language writes it. */
function translatedVersions(files, texts) {
	return [...competitors.products(files).values()]
		.filter(({ category }) => category)
		.map(({ version }) => {
			const text = versionText(version);
			return [version, text === null ? version : version.replace(text, () => texts.get(text))];
		});
}

/**
 * Joins the translations of every module.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed competitors files.
 * @param {Map<string, Record<string, string>>} translated Each module's sentences and their
 *   translation, by module folder.
 * @param {string} language The language, for the messages.
 * @returns {Record<string, string>} Every sentence and version shown, with its translation, sorted.
 * @throws {Error} Listing every missing, unused, diverging or unfaithful translation.
 */
function translate(files, translated, language) {
	const problems = [];
	const all = new Map();
	for (const [dir, texts] of shownTexts(files)) {
		const label = translationFile(dir, language);
		// Both sides name the products by their placeholders, like the file they translate.
		const translations = new Map(
			competitors.resolveText(Object.entries(translated.get(dir) ?? {}))
		);
		problems.push(...moduleProblems(texts, translations).map((text) => `${label}: ${text}`));
		for (const [text, translation] of translations) {
			if (all.has(text) && all.get(text) !== translation)
				problems.push(`${label}: « ${text} » is translated otherwise by another module`);
			all.set(text, translation);
		}
	}
	if (problems.length) throw new Error(`invalid translations:\n  ${problems.join('\n  ')}`);
	const shown = [...all, ...translatedVersions(files, all)];
	return Object.fromEntries(shown.sort(([a], [b]) => (a < b ? -1 : Number(a > b))));
}

/**
 * The translations of the repository.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files Its competitors files.
 * @returns {Record<string, Record<string, string>>} translate() for each language.
 */
function loadTranslations(files) {
	const read = (dir, language) => {
		const file = path.join(repoPaths.REPO_ROOT, translationFile(dir, language));
		return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
	};
	return Object.fromEntries(
		LANGUAGES.map((language) => [
			language,
			translate(files, new Map(files.map(({ dir }) => [dir, read(dir, language)])), language)
		])
	);
}

module.exports = Object.freeze({ LANGUAGES, loadTranslations, translate, translationFile });
