// apps/site/src/web/lib/server/catalogue.server.js

/**
 * ==============================================================================
 * MODULE: Comparison Catalogue Reader
 * DESCRIPTION:
 * Turns the products every module compares itself with (its competitors.json,
 * gathered in the content model) into what the comparison pages show: who has
 * what, the version read and its day, every source, what each does better and
 * how we differ. What no page read says stays unknown, never a no.
 * ==============================================================================
 */

import { withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { content } from './data.server.js';

/** The module that compares the presentation of web sites, not products. */
const PRESENTATION = 'site';
const WEB_ADDRESS = /^https?:/;

/** The key a page's words use for a feature or a fact of the files. */
const wordKey = (key) => key.replaceAll('-', '_');

/**
 * What writes the sentences of the files in a language.
 * @param {string} language The language.
 * @returns {(text: string) => string} The sentence in that language; it throws on one without
 *   a translation, which the generator of the content model already refuses.
 */
function sayIn(language) {
	if (language === DEFAULT_LANGUAGE) return (text) => text;
	const texts = withFrenchSpaces(content.comparison_translations[language]);
	return (text) => {
		if (!Object.hasOwn(texts, text)) throw new Error(`comparisons: no ${language} for « ${text} »`);
		return texts[text];
	};
}

/** Every page an entry's facts were read on, once each. */
function sourcesOf(product, features) {
	const read = [product, ...(product.facts ?? []), ...features].map(({ source }) => source);
	return [...new Set(read)].filter((source) => WEB_ADDRESS.test(source));
}

/** What the modules say of a product, null when they say nothing. */
function noteOf(modules, say) {
	const summary = modules.find((module) => module.summary)?.summary;
	const better = modules.flatMap((module) => module.they_do_better).map(say);
	const differ = modules.flatMap((module) => module.we_differ).map(say);
	return summary || better.length || differ.length
		? { summary: summary ? say(summary) : null, better, differ }
		: null;
}

/**
 * The products of some categories.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @param {string[]} categories Categories of the competitors schema.
 * @param {string[]} [shown] The features the page compares, by the keys of its words.
 * @returns {object[]} What the comparison components show, in alphabetical order; a feature is
 *   « yes », « partial », « no », or null when no page read says.
 * @throws {Error} When a category has no product, or no product has a feature: a table must not
 *   lose a column in silence.
 */
export function catalogueEntries(lang, categories, shown = []) {
	const language = lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	const say = sayIn(language);
	const products = content.comparisons.filter(({ category }) => categories.includes(category));
	for (const category of categories)
		if (!products.some((product) => product.category === category))
			throw new Error(`comparisons: no product in ${category}`);
	const entries = products.map((product) => {
		const modules = product.modules.filter(({ module }) => module !== PRESENTATION);
		const features = modules.flatMap((module) => module.features);
		const support = new Map(features.map((feature) => [wordKey(feature.key), feature.support]));
		return {
			id: product.id,
			name: product.name,
			systems: product.platforms.map((platform) => t(`compare.os.${platform}`)),
			features: Object.fromEntries(shown.map((id) => [id, support.get(id) ?? null])),
			version: say(product.version),
			released: product.released ?? null,
			price: product.price ? say(product.price) : null,
			read: product.checked,
			note: noteOf(modules, say),
			sources: sourcesOf(product, features)
		};
	});
	const lost = shown.find((id) => entries.every(({ features }) => features[id] === null));
	if (lost) throw new Error(`comparisons: no product says anything of ${lost}`);
	return entries.sort((a, b) => a.name.localeCompare(b.name, language));
}
