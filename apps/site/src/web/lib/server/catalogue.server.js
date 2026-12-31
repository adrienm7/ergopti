// apps/site/src/web/lib/server/catalogue.server.js

/**
 * ==============================================================================
 * MODULE: Comparison Catalogue Reader
 * DESCRIPTION:
 * Turns the products every module compares itself with (its competitors.json,
 * gathered in the content model) into what the comparison pages show: who has
 * what, the version read and its day, every source, what each does better and
 * how we differ. What no page read says stays unknown, never a no. Our own answers
 * are never unknown: they are read from the list of what our products do.
 * ==============================================================================
 */

import { withFrenchSpaces } from '../i18n/core.js';
import products from '#manifest/products.json' with { type: 'json' };
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { guideRoute } from './features.server.js';
import { ROUTES } from '../navigation.js';
import { content } from './data.server.js';
import { card } from './learn.server.js';

/** The module that compares the presentation of web sites, not products. */
const PRESENTATION = 'site';
const WEB_ADDRESS = /^https?:/;

/** The licenses whose code anyone can read, change and share. */
const OPEN = ['open-source', 'public-domain'];
/** The column answered by the license of each product. */
const OPEN_SOURCE = 'open_source';

/** Whether the license read makes a product open source, null when no page states one. */
function openSource(licence) {
	if (!licence) return null;
	return OPEN.includes(licence) ? 'yes' : 'no';
}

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

/** The answers of a product the page shows, each with the page it was read on. */
function answersOf(features, shown) {
	const read = new Map(features.map((feature) => [wordKey(feature.key), feature]));
	return shown.flatMap((id) => {
		const { support, source } = read.get(id) ?? {};
		return source && WEB_ADDRESS.test(source) ? [{ id, support, source }] : [];
	});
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
		support.set(OPEN_SOURCE, openSource(product.licence));
		const answers = answersOf(features, shown);
		const said = new Set(answers.map(({ source }) => source));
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
			answers,
			sources: sourcesOf(product, features).filter((source) => !said.has(source))
		};
	});
	const lost = shown.find((id) => entries.every(({ features }) => features[id] === null));
	if (lost) throw new Error(`comparisons: no product says anything of ${lost}`);
	return entries.sort((a, b) => a.name.localeCompare(b.name, language));
}

/** A tool of the Lab also runs on the site. */
const IN_LAB = { product: 'lab', web: true };
/** The module of the app itself, which holds the tools that change what a key does. */
const APP_MODULE = products.products.app.current.folder;
/** The product of ours each module compares, and whether the site runs it too. */
const OURS = {
	analyzer: IN_LAB,
	optimizer: IN_LAB,
	editor: IN_LAB,
	ergotype: { product: 'trainer', web: true },
	hotstrings: { product: 'app', web: false },
	'touch-keyboard': { product: 'app', web: false },
	[APP_MODULE]: { product: 'app', web: false }
};
/** The article on coming from a tool to ours, by the tool's id. */
const MOVES = {
	alfred: 'how-to-move-from-alfred-snippets',
	autohotkey: 'how-to-move-from-autohotkey',
	espanso: 'how-to-move-from-espanso',
	kanata: 'how-to-move-from-kanata',
	'karabiner-elements': 'how-to-move-from-karabiner-elements',
	'macos-text-replacements': 'how-to-import-macos-text-replacements',
	raycast: 'how-to-move-from-raycast-snippets',
	'text-blaze': 'how-to-move-from-text-blaze',
	textexpander: 'how-to-move-from-textexpander'
};
/** Every tool of ours is free and its source is public. */
const OUR_TERMS = { licence: 'open-source', price: 'free' };

/** The features a table shows, each « yes », « partial », « no » or null. */
function supportOf(features, shown) {
	const support = new Map(features.map(({ key, support: has }) => [wordKey(key), has]));
	return Object.fromEntries(shown.map((id) => [id, support.get(id) ?? null]));
}

/** What a page says of a product after its name. */
const judgementOf = ({ description, strengths, weaknesses, best_for: best }, say) => ({
	description: say(description),
	strengths: strengths.map(say),
	weaknesses: weaknesses.map(say),
	best: say(best)
});

/** Our side of a module, as the generator answered it. */
function sideOf(module) {
	const side = content.comparison_ours.find((entry) => entry.module === module);
	if (!side) throw new Error(`comparisons: ${module} says nothing of ours`);
	return side;
}

/**
 * Our own row of a table: every answer is a yes, a partly or a no, never unknown.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @param {string} module The module whose competitors.json ties our answers.
 * @param {string[]} shown The features the page compares, by the keys of its words.
 * @returns {{id: string, name: string, ours: true, route: string, systems: string[],
 *   features: Record<string, string>, details: Record<string, string[]>,
 *   guides: Record<string, string|null>, price: string}} The guides are the pages that show how
 *   to use each; the
 *   details say why an answer is only partly: the systems that lack it, those that will have
 *   it, then what it leaves out.
 * @throws {Error} When a column is tied to nothing we do.
 */
export function ourEntry(lang, module, shown) {
	const language = lang ?? DEFAULT_LANGUAGE;
	const { t, locale } = translator(language);
	const any = new Intl.ListFormat(locale, { type: 'disjunction' });
	const say = sayIn(language);
	const { product, web } = OURS[module];
	const side = sideOf(module);
	const answers = new Map(side.features.map((feature) => [wordKey(feature.key), feature]));
	const lost = shown.find((id) => !answers.has(id));
	if (lost) throw new Error(`comparisons: ${module} ties ${lost} to nothing we do`);
	const names = (systems) => systems.map((system) => t(`compare.os.${system}`));
	const absence = (key, systems) =>
		systems.length > 0 ? [t(`compare.table.${key}`, { systems: any.format(names(systems)) })] : [];
	const why = ({ missing, planned, limit }) => [
		...absence('not_on', missing),
		...absence('not_on_yet', planned),
		...(limit ? [`${say(limit)}.`] : [])
	];
	return {
		id: 'ours',
		name: products.products[product].current.display,
		ours: true,
		route: ROUTES[product],
		systems: names([...(web ? ['web'] : []), ...side.systems]),
		features: Object.fromEntries(shown.map((id) => [id, answers.get(id).support])),
		details: Object.fromEntries(shown.map((id) => [id, why(answers.get(id))])),
		guides: Object.fromEntries(
			shown.map((id) => {
				const { guide } = answers.get(id);
				return [id, guide && guideRoute(guide)];
			})
		),
		price: say(OUR_TERMS.price)
	};
}

/** Our own tool of a family, by the rules of the others. */
const ourTool = (lang, module, shown, say) => ({
	...judgementOf(sideOf(module), say),
	...ourEntry(lang, module, shown),
	licence: OUR_TERMS.licence
});

/**
 * The tools of one family, ours first: what each does, its strengths, its weaknesses, the use
 * it is right for, and whether it is still changing.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @param {string} module The module whose competitors.json holds the family.
 * @param {string[]} shown The features the page compares, by the keys of its words.
 * @returns {object[]} The tools, the others in alphabetical order.
 * @throws {Error} When no tool of the family has one of the features.
 */
export function familyTools(lang, module, shown) {
	const language = lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	const say = sayIn(language);
	const tools = content.comparisons.flatMap((product) => {
		const said = product.modules.find((entry) => entry.module === module);
		if (!said || !product.description) return [];
		const features = supportOf(said.features, shown);
		// A module may note a detail of a product of another family: it is not one of this one.
		if (Object.values(features).every((support) => support === null)) return [];
		return {
			...judgementOf(product, say),
			id: product.id,
			name: product.name,
			url: product.url,
			systems: product.platforms.map((platform) => t(`compare.os.${platform}`)),
			features,
			licence: product.licence ?? null,
			price: say(product.price),
			activity: product.activity ?? null,
			move: MOVES[product.id] ? card(language, 'articles', MOVES[product.id]) : null,
			read: product.checked,
			sources: sourcesOf(product, said.features)
		};
	});
	const lost = shown.find((id) => tools.every(({ features }) => features[id] === null));
	if (lost) throw new Error(`comparisons: no ${module} says anything of ${lost}`);
	const others = tools.sort((a, b) => a.name.localeCompare(b.name, language));
	return [ourTool(lang, module, shown, say), ...others];
}
