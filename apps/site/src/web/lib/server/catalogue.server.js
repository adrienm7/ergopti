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

import { translator } from '../i18n/index.js';
import { content } from './data.server.js';

const { t } = translator();
/** The module that compares the presentation of web sites, not products. */
const PRESENTATION = 'site';
const WEB_ADDRESS = /^https?:/;

/** The key a page's words use for a feature or a fact of the files. */
const wordKey = (key) => key.replaceAll('-', '_');

/** Every page an entry's facts were read on, once each. */
function sourcesOf(product, features) {
	const read = [product, ...(product.facts ?? []), ...features].map(({ source }) => source);
	return [...new Set(read)].filter((source) => WEB_ADDRESS.test(source));
}

/** What the modules say of a product, null when they say nothing. */
function noteOf(modules) {
	const summary = modules.find((module) => module.summary)?.summary ?? null;
	const better = modules.flatMap((module) => module.they_do_better);
	const differ = modules.flatMap((module) => module.we_differ);
	return summary || better.length || differ.length ? { summary, better, differ } : null;
}

/**
 * The products of some categories.
 * @param {string[]} categories Categories of the competitors schema.
 * @param {string[]} [shown] The features the page compares, by the keys of its words.
 * @returns {object[]} What the comparison components show, in alphabetical order; a feature is
 *   « yes », « partial », « no », or null when no page read says.
 * @throws {Error} When a category has no product, or no product has a feature: a table must not
 *   lose a column in silence.
 */
export function catalogueEntries(categories, shown = []) {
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
			version: product.version,
			released: product.released ?? null,
			price: product.price ?? null,
			read: product.checked,
			note: noteOf(modules),
			sources: sourcesOf(product, features)
		};
	});
	const lost = shown.find((id) => entries.every(({ features }) => features[id] === null));
	if (lost) throw new Error(`comparisons: no product says anything of ${lost}`);
	return entries.sort((a, b) => a.name.localeCompare(b.name, 'en'));
}
