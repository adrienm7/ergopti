// tools/lib/features/store-texts.cjs

/**
 * ==============================================================================
 * MODULE: Store Texts
 * DESCRIPTION:
 * The texts of the application stores, composed from the user features: what the
 * phone keyboard does on that system and nothing else, the facts of the project,
 * and what the current version brings. One folder per store, in the layout
 * fastlane reads (« supply » for Google Play, « deliver » for the App Store).
 *
 * FEATURES & RATIONALE:
 * 1. A feature the system does not have is never named: its state is asked first.
 * 2. Those of importance 1 must all fit; those of importance 2 fill what is left.
 * 3. A text over its limit throws here, not in the form of the store.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { fillText } = require('../product/products.cjs');
const { FOLDERS, LIMITS, androidRelease } = require('./user-feature-outputs.cjs');

const PRESENT = new Set(['done', 'beta']);
/** What the texts must name, then what they name if there is room. */
const [MUST, MAY] = [1, 2];

const sizeOf = (text) => [...text].length;

/** What a system has of the features. */
const present = (features, system) =>
	features.filter(({ states }) => PRESENT.has(states[system].state));

/** The line of a feature, with what differs on that system. */
function lineOf(feature, system, language) {
	const { name, summary } = feature.text[language];
	const note = feature.states[system].note?.[language];
	return `• ${name}${language === 'fr' ? ' : ' : ': '}${summary}${note ? ` ${note}` : ''}`;
}

/** The features under the headings of their categories. */
function sections(features, categories, system, language) {
	return categories
		.map((category) => ({
			title: category[language].toLocaleUpperCase(language),
			lines: features
				.filter((feature) => feature.category === category.id)
				.map((feature) => lineOf(feature, system, language))
		}))
		.filter(({ lines }) => lines.length > 0)
		.map(({ title, lines }) => [title, ...lines].join('\n'));
}

/**
 * The long text of a store.
 * @param {object} model What loadUserFeatures() gives.
 * @param {object} registry The registry of the user features.
 * @param {{system: string, language: string, most: number}} where The page and its limit.
 * @returns {string} The text.
 * @throws {Error} When what it must say does not fit.
 */
function description(model, registry, { system, language, most }) {
	const words = registry.stores.texts[language];
	const has = present(model.features, system);
	const facts = registry.facts
		.filter(({ systems }) => !systems || systems.includes(system))
		.map((fact) => `• ${fact[language]}`);
	const { stage } = model.systems.find(({ id }) => id === system);
	const speaks = has.some(({ id }) => id === 'interface-languages');
	const end = [
		[words.private, ...facts].join('\n'),
		...(!speaks && words.french_only ? [words.french_only] : []),
		...(stage ? [registry.stages[stage][language]] : [])
	];
	const compose = (features) =>
		fillText(
			[words.intro, ...sections(features, model.categories, system, language), ...end].join('\n\n')
		);
	const kept = has.filter(({ importance }) => importance === MUST);
	if (sizeOf(compose(kept)) > most)
		throw new Error(
			`store texts: the features of importance 1 do not fit ${system} in ${language}`
		);
	for (const feature of has.filter(({ importance }) => importance === MAY))
		if (sizeOf(compose([...kept, feature])) <= most) kept.push(feature);
	// The order of the pages, whatever was added last.
	return compose(has.filter((feature) => kept.includes(feature)));
}

/** As many keywords as the App Store takes, those of the main features first. */
function keywords(model, { system, language, most }) {
	const words = [...present(model.features, system)]
		.sort((a, b) => a.importance - b.importance)
		.flatMap(({ text }) => text[language].keywords);
	let kept = '';
	for (const word of new Set(words)) {
		const next = kept ? `${kept},${word}` : word;
		if (sizeOf(next) <= most) kept = next;
	}
	return kept;
}

/**
 * What a version brings: the features that exist since it or since one of its corrections.
 * @param {object[]} features The features.
 * @param {string} family computers, android or ios.
 * @param {string} version Such as « 0.45.1 ».
 * @returns {object[]} Those of the same major and minor numbers.
 */
function newIn(features, family, version) {
	const minor = (text) => text.split('.').slice(0, 2).join('.');
	return features.filter(({ since }) => since[family] && minor(since[family]) === minor(version));
}

/** The note of a version, whole lines only. */
function releaseNote(model, words, { system, language, version, most }) {
	const fresh = present(version ? newIn(model.features, system, version) : [], system);
	if (fresh.length === 0) return words.no_new;
	let text = words.new;
	for (const feature of fresh) {
		const next = `${text}\n${lineOf(feature, system, language)}`;
		if (sizeOf(next) <= most) text = next;
	}
	return text;
}

/** The files of Google Play, by their path in its folder. */
function googlePlay(model, registry, language, limits) {
	const words = registry.stores.texts[language];
	const { system } = registry.stores['google-play'];
	const release = androidRelease();
	return {
		'title.txt': words.title,
		'short_description.txt': words.short,
		'full_description.txt': description(model, registry, {
			system,
			language,
			most: limits['full_description.txt']
		}),
		[`changelogs/${release.code}.txt`]: releaseNote(model, words, {
			system,
			language,
			version: release.name,
			most: limits.changelogs
		})
	};
}

/** The files of the App Store. */
function appStore(model, registry, language, limits) {
	const words = registry.stores.texts[language];
	const { system } = registry.stores['app-store'];
	const at = (file) => ({ system, language, most: limits[file] });
	return {
		'name.txt': words.title,
		'subtitle.txt': words.subtitle,
		'promotional_text.txt': words.promotion,
		'description.txt': description(model, registry, at('description.txt')),
		'keywords.txt': keywords(model, at('keywords.txt')),
		'release_notes.txt': releaseNote(model, words, at('release_notes.txt'))
	};
}

const STORES = Object.freeze({ 'google-play': googlePlay, 'app-store': appStore });

/**
 * Every text of every store.
 * @param {object} model What loadUserFeatures() gives.
 * @param {object} registry The registry of the user features.
 * @returns {Record<string, string>} The texts by « store/language/file ».
 * @throws {Error} When a text is over the limit of its store.
 */
function storeTexts(model, registry) {
	const out = {};
	for (const [store, write] of Object.entries(STORES))
		for (const language of model.languages) {
			const limits = LIMITS[store];
			for (const [file, raw] of Object.entries(write(model, registry, language, limits))) {
				const text = fillText(raw);
				const most = limits[file] ?? limits[path.posix.dirname(file)];
				if (sizeOf(text) > most)
					throw new Error(
						`store texts: ${store}/${FOLDERS[language]}/${file} has ${sizeOf(text)} characters, at most ${most}`
					);
				out[path.posix.join(store, FOLDERS[language], file)] = `${text}\n`;
			}
		}
	return out;
}

module.exports = Object.freeze({ description, keywords, newIn, storeTexts });
