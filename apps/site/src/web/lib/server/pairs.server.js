// apps/site/src/web/lib/server/pairs.server.js

/**
 * ==============================================================================
 * MODULE: Compared Pairs
 * DESCRIPTION:
 * The pages that compare two layouts: their words (content/compare) with every
 * figure filled from the measures and from the layouts' files, and what their
 * drawings and tables show. A claim the data no longer backs stops the build.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import catalogue from '../../content/compare/pairs.json';
import metrics from '../../content/data/_generated/layout_metrics.json';
import {
	MAIN_TEXTS,
	NEAR_TIE,
	aheadOn,
	averageMark,
	checkAverages,
	checkClaims,
	checkHalves,
	measured,
	percentFewer,
	winsIn,
	withFigures
} from '../compare/figures.js';
import { fillProducts, productNames, withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { ROUTES } from '../navigation.js';
import { content, fingerShares } from './data.server.js';
import { appText } from './driver-files.server.js';
import {
	CODE_SYMBOLS,
	DIGITS,
	LAYERS,
	handOf,
	isOnLetterRows,
	letterKeys,
	referenceLayout,
	registryLayout,
	sharedLetters,
	stillBoard,
	wayToType
} from './layout-keys.server.js';

/** The words of every pair, by address and language. */
const WORDS = import.meta.glob('../../content/compare/*/*.json', {
	eager: true,
	import: 'default'
});
/** What the table of measures shows, in order. */
const MEASURES = [
	'sfb',
	'sfs',
	'lsb',
	'scissors',
	'pinky_ring',
	'redirect',
	'roll_in',
	'roll_out',
	'alternation',
	'home_row',
	'pinky_load',
	'distance'
];
/** The layout the score is indexed on. */
const REFERENCE = 'qwerty';
const LANGUAGES = Object.keys(MAIN_TEXTS);
/** The class of a key both layouts give to the same letter. */
const SAME_KEY = 'same-key';
const SEPARATOR = '-vs-';
/** The licence's identifier, which its publisher writes with spaces. */
const CREATIVE_COMMONS = /^CC-(.+)-([\d.]+)$/;
const MONTH = /^\d{4}-\d{2}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const UNITS = { '%': { en: '%', fr: '\u00a0%' }, mm: { en: '\u00a0mm', fr: '\u00a0mm' } };
const NAMES = productNames(products);

/** The address of a pair, in its one order. */
const addressOf = ({ layouts }) => layouts.join(SEPARATOR);

/**
 * The addresses of the pages, for the prerenderer.
 * @returns {string[]} One per pair.
 */
export const pairAddresses = () => catalogue.pairs.map(addressOf);

/** What prints numbers and days in a language. */
function printer(language) {
	const { locale, number } = translator(language);
	const day = (options) => new Intl.DateTimeFormat(locale, { ...options, timeZone: 'UTC' });
	const days = day({ dateStyle: 'long' });
	const months = day({ month: 'long', year: 'numeric' });
	const rounded = (value, digits) =>
		number(value, { minimumFractionDigits: digits, maximumFractionDigits: digits });
	return {
		plain: number,
		date: (iso) => (MONTH.test(iso) ? months : days).format(new Date(iso)),
		measure: ({ value, digits, unit }) => rounded(value, digits) + (UNITS[unit]?.[language] ?? ''),
		percent: (value) => rounded(value, 1) + UNITS['%'][language]
	};
}

/** A licence's identifier as its publisher writes it. */
const licenceOf = ({ facts }) => facts.licence.replace(CREATIVE_COMMONS, 'CC $1 $2');

/** The keys of the letters of any layout with a file here: the registry's, or a usual one's. */
const letterKeysOf = (id) =>
	letterKeys(
		content.layouts.some((layout) => layout.id === id) ? registryLayout(id) : referenceLayout(id)
	);

/** A layout of a pair: its names in every source, its file read. */
function layoutOf(slug) {
	const entry = catalogue.layouts[slug];
	if (!entry) throw new Error(`layout comparison: no layout ${slug}`);
	const facts = content.layouts.find(({ id }) => id === entry.registry);
	return { slug, ...entry, facts, model: registryLayout(entry.registry) };
}

/** Check what the words say of the layouts' files. */
function checkFiles(
	{ right_hand = {}, digits = {}, nothing_kept_from, symbols_on_letter_rows = [] },
	layouts
) {
	const model = (slug) => layouts.find((layout) => layout.slug === slug).model;
	const need = (holds, what) => {
		if (!holds) throw new Error(`layout comparison: the file of ${what} no longer agrees`);
	};
	for (const [slug, letters] of Object.entries(right_hand))
		for (const letter of letters)
			need(handOf(wayToType(model(slug), letter).code) === 'right', `${slug} (${letter})`);
	for (const [slug, layer] of Object.entries(digits))
		for (const digit of DIGITS)
			need(wayToType(model(slug), digit)?.layer === layer, `${slug} (${digit})`);
	if (nothing_kept_from)
		for (const { slug, registry } of layouts)
			need(
				sharedLetters(letterKeysOf(nothing_kept_from), letterKeysOf(registry)).length === 0,
				`${slug} (${nothing_kept_from})`
			);
	for (const slug of symbols_on_letter_rows)
		for (const { layer, code } of symbolWays(model(slug)))
			need(layer !== 'option' || isOnLetterRows(code), `${slug} (${code})`);
}

/** How a layout types each symbol of code one press can type. */
const symbolWays = (model) =>
	CODE_SYMBOLS.map((symbol) => wayToType(model, symbol)).filter((way) => way !== null);

/** What the slots of the words are worth. */
function figuresOf(pair, layouts, language) {
	const print = printer(language);
	const letters = Object.fromEntries(
		layouts.map(({ slug, registry }) => [slug, letterKeysOf(registry)])
	);
	const [first, second] = layouts.map(({ slug }) => letters[slug]);
	const metricsOf = (slug) => {
		const layout = layouts.find((candidate) => candidate.slug === slug);
		if (!layout) throw new Error(`layout comparison: ${slug} is not of this pair`);
		return layout.metrics;
	};
	const layerCounts = (slug, layer) =>
		symbolWays(layouts.find((layout) => layout.slug === slug).model).filter(
			(way) => way.layer === layer
		).length;
	const quote = (value) => {
		if (value === undefined) throw new Error('layout comparison: a quoted figure has no value');
		if (typeof value === 'number') return print.plain(value);
		return DAY.test(value) || MONTH.test(value) ? print.date(value) : value;
	};
	const families = {
		ahead: (slug, of) => print.plain(winsIn(metrics, of, layouts)[slug]),
		average: (id, of) =>
			print.measure(averageMark(metrics, of, catalogue.layouts[id]?.metrics ?? id)),
		fewer: (text, measure, slug) => {
			const other = layouts.find((layout) => layout.slug !== slug).metrics;
			return (
				print.plain(percentFewer(metrics, text, measure, metricsOf(slug), other)) +
				UNITS['%'][language]
			);
		},
		license: (slug) => licenceOf(layouts.find((layout) => layout.slug === slug)),
		finger: (text, finger, slug) => {
			const corpus = metrics.corpora.find(({ id }) => id === MAIN_TEXTS[text]);
			const { finger_shares } = corpus.results.find(({ layout }) => layout === metricsOf(slug));
			return print.percent(finger_shares[finger]);
		},
		kept: (from, slug) => {
			if (from === 'letters') return print.plain(first.size);
			if (from === 'each_other') return print.plain(sharedLetters(first, second).length);
			if (!pair.kept_from.includes(from)) throw new Error(`layout comparison: no ${from} here`);
			return print.plain(sharedLetters(letterKeysOf(from), letters[slug]).length);
		},
		keys: (slug, layer) => {
			if (slug === 'symbols') return print.plain(CODE_SYMBOLS.length);
			if (!LAYERS.includes(layer)) throw new Error(`layout comparison: no layer ${layer}`);
			return print.plain(layerCounts(slug, layer));
		},
		quoted: (id) => quote(pair.quoted[id]),
		reference: (text) => print.plain(measured(metrics, text, 'mark', REFERENCE).value),
		version: (slug) => layouts.find((layout) => layout.slug === slug).facts.version
	};
	return ([family, ...path]) =>
		families[family]
			? families[family](...path)
			: print.measure(measured(metrics, family, path[0], metricsOf(path[1])));
}

/** The words of a pair in a language, their figures filled. */
function wordsOf(pair, layouts, language) {
	const words = WORDS[`../../content/compare/${addressOf(pair)}/${language}.json`];
	if (!words) throw new Error(`layout comparison: ${addressOf(pair)} has no ${language}`);
	const named = withFigures(words, figuresOf(pair, layouts, language));
	const filled = JSON.parse(fillProducts(JSON.stringify(named), NAMES));
	return language === 'fr' ? withFrenchSpaces(filled) : filled;
}

/** The two values of a measure as the tables print them, the better one marked. */
function cells(text, measure, layouts, print) {
	const ahead = aheadOn(metrics, text, measure, layouts);
	return layouts.map(({ slug, metrics: id }) => ({
		slug: `${text}-${slug}`,
		value: print.measure(measured(metrics, text, measure, id)),
		best: ahead === slug
	}));
}

/** The rows of the table of facts: the better cell marked, a real lack marked too. */
function factRows(pair, words) {
	return Object.entries(pair.facts).map(([id, { ahead, lack = false }]) => {
		const fact = words.facts[id];
		if (!fact) throw new Error(`layout comparison: no words for the fact ${id}`);
		return {
			id,
			name: fact.name,
			cells: pair.layouts.map((slug) => ({
				slug,
				value: fact[slug],
				best: slug === ahead,
				good: lack ? slug === ahead : undefined
			}))
		};
	});
}

/** The keys of a layout as a drawing, those of the shared letters marked. */
function drawingOf({ slug, model }, shared) {
	const marks = Object.fromEntries(shared.map((code) => [code, { classes: [SAME_KEY] }]));
	return stillBoard(model, { single: 'base', keys: marks }, `board-${slug}`);
}

/**
 * The pages of the pairs, for a list of links.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {{path: string, heading: string}[]} One per pair.
 */
export const pairLinks = (lang) =>
	catalogue.pairs.map((pair) => ({
		path: `${ROUTES.compare}/${addressOf(pair)}`,
		heading: wordsOf(pair, pair.layouts.map(layoutOf), lang ?? DEFAULT_LANGUAGE).heading
	}));

/**
 * What the page of a pair shows.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @param {string} address The pair's address.
 * @returns {object|null} The page's data, null when there is no such pair.
 * @throws {Error} When the words say what the data contradicts.
 */
export function pairPage(lang, address) {
	const pair = catalogue.pairs.find((candidate) => addressOf(candidate) === address);
	if (!pair) return null;
	const language = lang ?? DEFAULT_LANGUAGE;
	const print = printer(language);
	const layouts = pair.layouts.map(layoutOf);
	checkClaims(metrics, pair.claims, layouts);
	checkHalves(metrics, pair.half ?? {}, layouts);
	checkAverages(metrics, pair.averages ?? {});
	checkFiles(pair.files, layouts);
	const words = wordsOf(pair, layouts, language);
	const [first, second] = layouts.map(({ registry }) => letterKeysOf(registry));
	const shared = sharedLetters(first, second);
	const ids = layouts.map((layout) => layout.metrics);
	return {
		path: `${ROUTES.compare}/${address}`,
		reviewed: pair.reviewed,
		words,
		facts: factRows(pair, words),
		layouts: layouts.map((layout) => ({
			slug: layout.slug,
			name: layout.facts.name,
			version: layout.facts.version,
			author: layout.facts.author,
			licence: licenceOf(layout),
			homepage: layout.facts.homepage,
			ours: layout.catalogue === null,
			svg: drawingOf(
				layout,
				shared.map((letter) => first.get(letter))
			)
		})),
		texts: LANGUAGES.map((id) => ({
			language: id,
			rows: metrics.corpora
				.filter((corpus) => corpus.language === id)
				.map((corpus) => ({
					id: corpus.id,
					licence: corpus.licence,
					url: corpus.url,
					cells: cells(corpus.id, 'mark', layouts, print)
				}))
		})),
		measures: MEASURES.map((id) => ({
			id,
			name: appText(metrics.metrics.find((metric) => metric.id === id).name, language),
			cells: LANGUAGES.flatMap((text) => cells(text, id, layouts, print))
		})),
		languages: LANGUAGES,
		fingers: fingerShares(MAIN_TEXTS.fr, ids),
		near: print.plain(NEAR_TIE * 100) + UNITS['%'][language],
		sources: pair.sources.map(({ title, ...source }) => ({
			...source,
			title: typeof title === 'string' ? title : title[language]
		})),
		lab: `${ROUTES.lab}/comparer?${new URLSearchParams({
			corpus: MAIN_TEXTS.fr,
			layouts: ids.join(','),
			details: ids[0],
			versus: ids[1]
		})}`
	};
}
