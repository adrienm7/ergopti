// tools/lib/site/competitors/competitors-translation.cjs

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
 *    its language writes them.
 *    French addresses nobody, like the rest of the site.
 * 3. Two modules that share a sentence translate it alike.
 * 4. Pure core: translate() takes the parsed files, so the gate's self-tests
 *    plant broken ones without touching the tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../repo-paths.cjs');
const competitors = require('./competitors.cjs');
const readmeSection = require('./competitors-readme.cjs');
const { judgement } = require('./competitors-judgement.cjs');
const { figuresOf } = require('../../text/figures.cjs');
const { addressedWords } = require('../../text/french-voice.cjs');

/** The languages the website adds to English. */
const LANGUAGES = Object.freeze(['fr']);

/** The module whose products the website does not compare: it judges web sites. */
const NOT_SHOWN = 'site';

/** The folder of the packages, whose READMEs the website shows. */
const PACKAGES = `${repoPaths.rel('packages')}/`;

/** The words around the facts of a README's Competitors section, by language. */
const SECTION_WORDS = Object.freeze({
	fr: Object.freeze({
		heading: 'Concurrents',
		intro:
			'Les faits, leurs sources et leurs dates sont dans [competitors.json](competitors.json), et leur traduction dans [competitors.fr.json](competitors.fr.json).',
		compared: (version, day) => `comparé dans sa version ${version}, le ${day}`,
		platforms: Object.freeze({
			...competitors.PLATFORM_NAMES,
			web: 'web',
			firmware: 'micrologiciel de clavier',
			service: 'service en ligne'
		}),
		licences: Object.freeze({
			proprietary: 'propriétaire',
			'open-source': 'libre',
			'source-available': 'code consultable',
			'public-domain': 'domaine public'
		}),
		noLicence: 'licence non indiquée',
		shared: 'Faits communs :',
		better: 'Fait mieux :',
		taken: 'Repris :',
		difference: 'Différence voulue :',
		colon: ' :',
		semicolon: ' ;'
	})
});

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

/** What the comparison pages say of an entry. */
const saidOf = (entry) => [entry.summary, ...entry.better, ...entry.differences];

/**
 * The sentences the website shows, by the module that holds them: on the comparison pages, which
 * group the products by category, and in the README of a package, on its own page.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed files.
 * @returns {Map<string, Set<string>>} The sentences by module folder.
 */
function shownTexts(files) {
	const shown = new Map(files.map(({ dir }) => [dir, new Set()]));
	const owner = new Map();
	for (const { dir, file } of files)
		for (const { id, product } of file.competitors) if (product) owner.set(id, { dir, product });
	const add = (dir, texts) => texts.filter(Boolean).forEach((text) => shown.get(dir).add(text));
	for (const { dir, module, file } of files) {
		if (module !== NOT_SHOWN)
			add(dir, [...judgement(file.ours), ...(file.ergopti ?? []).map(({ limit }) => limit)]);
		for (const entry of file.competitors) {
			const { dir: held, product } = owner.get(entry.id);
			const compared = Boolean(product.category) && module !== NOT_SHOWN;
			const packaged = dir.startsWith(PACKAGES);
			if (compared || packaged) {
				add(dir, saidOf(entry));
				add(held, [product.price, versionText(product.version), ...judgement(product)]);
			}
			if (packaged) {
				add(dir, [entry.notes, ...entry.taken.map(({ what }) => what)]);
				add(
					held,
					(product.references ?? []).flatMap(({ label, why }) => [label, why])
				);
			}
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
		.map(({ version }) => ({ version, text: versionText(version) }))
		.filter(({ text }) => text === null || texts.has(text))
		.map(({ version, text }) => [
			version,
			text === null ? version : version.replace(text, () => texts.get(text))
		]);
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
	return Object.fromEntries(shown.sort(([a], [b]) => (a < b ? -1 : 1)));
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

/**
 * The Competitors section of a package's README in a language, which nobody writes.
 * @param {ReturnType<typeof competitors.validateCompetitors>[number]} file The package's file.
 * @param {Map<string, object>} byId The products by id.
 * @param {string} language A code of LANGUAGES.
 * @param {Record<string, string>} texts The translations of loadTranslations().
 * @returns {{heading: string, markdown: string}} The section.
 */
function translatedSection(file, byId, language, texts) {
	const say = (text) => {
		if (!Object.hasOwn(texts, text)) throw new Error(`competitors: no ${language} for « ${text} »`);
		return texts[text];
	};
	const words = { ...SECTION_WORDS[language], say };
	// Its markers are for the generator of README.md.
	const markdown = readmeSection
		.renderReadmeSection(file, byId, words)
		.replace(readmeSection.README_BEGIN, '')
		.replace(readmeSection.README_END, '')
		.trim();
	return { heading: words.heading, markdown };
}

module.exports = Object.freeze({
	LANGUAGES,
	loadTranslations,
	translate,
	translatedSection,
	translationFile
});
