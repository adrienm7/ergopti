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
	aheadOnAverage,
	averageMark,
	checkAverages,
	checkClaims,
	checkHalves,
	checkLevelAverages,
	measured,
	percentFewer,
	winsIn,
	withFigures
} from '../compare/figures.js';
import { fillProducts, productNames, withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { SITE_GEOMETRY } from '../keyboard/siteGeometry.js';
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
	modelOfKeys,
	registryLayout,
	sharedLetters,
	stillBoard,
	wayToType
} from './layout-keys.server.js';
import { pressedBoard } from './pressed-boards.server.js';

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
/** What the tables of scores group the texts by. */
const TEXT_GROUPS = [...LANGUAGES, 'code'];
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

/** A text, or the text of a language where they differ. */
const inLanguage = (value, language) =>
	value !== null && typeof value === 'object' ? value[language] : value;

/** Any measured layout as keyviz reads it: the registry's file, or the keys of the measures. */
function modelOf(id) {
	const file = content.layouts.find((layout) => layout.id === id);
	if (file) return registryLayout(id, file.keycode_convention);
	const found = metrics.layouts.find((layout) => layout.id === id);
	if (!found) throw new Error(`layout comparison: ${id} is not measured`);
	return modelOfKeys(found.name, found.keys);
}

/** The keys of the letters of any measured layout. */
const letterKeysOf = (id) => letterKeys(modelOf(id));

/** What is known of a layout: from its registry file, completed or replaced by what is declared. */
function factsOf({ registry, facts = {} }, language) {
	const declared = Object.fromEntries(
		Object.entries(facts).map(([key, value]) => [key, inLanguage(value, language)])
	);
	const file = content.layouts.find(({ id }) => id === registry) ?? {};
	const known = { ...file, ...declared };
	return {
		...known,
		// A name is never cut at its hyphen.
		name: known.name.replaceAll('-', '\u2011'),
		licence: known.licence?.replace(CREATIVE_COMMONS, 'CC $1 $2')
	};
}

/** A layout of a pair: its names in every source, its keys read. */
function layoutOf(slug, language) {
	const entry = catalogue.layouts[slug];
	if (!entry) throw new Error(`layout comparison: no layout ${slug}`);
	const facts = factsOf(entry, language);
	return { slug, ...entry, facts, model: modelOf(entry.registry ?? entry.metrics) };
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
		for (const { slug, model: read } of layouts)
			need(
				sharedLetters(letterKeysOf(nothing_kept_from), letterKeys(read)).length === 0,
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
	const letters = Object.fromEntries(layouts.map(({ slug, model }) => [slug, letterKeys(model)]));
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
		license: (slug) => layouts.find((layout) => layout.slug === slug).facts.licence,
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

/** What a row of the table of facts shows: a mean score, a measure, or the pair's own words. */
function factOf({ average, measure, ahead }, id, layouts, words, print) {
	if (average)
		return {
			ahead: aheadOnAverage(metrics, average, layouts),
			valueOf: ({ metrics: layout }) => print.measure(averageMark(metrics, average, layout))
		};
	if (measure) {
		const [text, name] = measure.split('.');
		return {
			ahead: aheadOn(metrics, text, name, layouts),
			valueOf: ({ metrics: layout }) => print.measure(measured(metrics, text, name, layout))
		};
	}
	if (!words.facts[id]) throw new Error(`layout comparison: no words for the fact ${id}`);
	return { ahead, valueOf: ({ slug }) => words.facts[id][slug] };
}

/** The table of facts: the better cell marked, a real lack marked too. */
function factRows(pair, layouts, words, language) {
	const print = printer(language);
	const { t } = translator(language);
	return Object.entries(pair.facts).map(([id, fact]) => {
		const { ahead, valueOf } = factOf(fact, id, layouts, words, print);
		return {
			id,
			name: t(`compare.pair.facts.rows.${id}`),
			cells: layouts.map((layout) => ({
				slug: layout.slug,
				value: valueOf(layout),
				best: layout.slug === ahead,
				good: fact.lack ? layout.slug === ahead : undefined
			}))
		};
	});
}

/** The keys of a layout as a drawing, those of the shared letters marked, to press when its file is here. */
function drawingOf({ slug, model, metrics: id }, shared, language) {
	const keys = Object.fromEntries(shared.map((code) => [code, { classes: [SAME_KEY] }]));
	const name = `board-${slug}`;
	return (
		pressedBoard(id, SITE_GEOMETRY, language, { name, keys }) ?? {
			svg: stillBoard(model, { single: 'base', keys }, name)
		}
	);
}

/**
 * The pages of the pairs, for a list of links.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {{path: string, names: string[]}[]} One per pair.
 */
export const pairLinks = (lang) =>
	catalogue.pairs.map((pair) => ({
		path: `${ROUTES.compare}/${addressOf(pair)}`,
		names: pair.layouts.map(
			(slug) => factsOf(catalogue.layouts[slug], lang ?? DEFAULT_LANGUAGE).name
		)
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
	const layouts = pair.layouts.map((slug) => layoutOf(slug, language));
	checkClaims(metrics, pair.claims, layouts);
	checkHalves(metrics, pair.half ?? {}, layouts);
	checkAverages(metrics, pair.averages ?? {});
	checkLevelAverages(metrics, pair.level_averages ?? [], layouts);
	checkFiles(pair.files, layouts);
	const words = wordsOf(pair, layouts, language);
	const [first, second] = layouts.map(({ model }) => letterKeys(model));
	const shared = sharedLetters(first, second);
	const ids = layouts.map((layout) => layout.metrics);
	return {
		path: `${ROUTES.compare}/${address}`,
		reviewed: pair.reviewed,
		words,
		facts: factRows(pair, layouts, words, language),
		layouts: layouts.map((layout) => ({
			slug: layout.slug,
			name: layout.facts.name,
			credit: [layout.facts.name, layout.facts.version].filter(Boolean).join(' '),
			author: [layout.facts.author, layout.facts.licence].filter(Boolean).join(', '),
			homepage: layout.facts.homepage ?? null,
			about: layout.facts.about ?? null,
			ours: layout.catalogue === null,
			...drawingOf(
				layout,
				shared.map((letter) => first.get(letter)),
				language
			)
		})),
		texts: TEXT_GROUPS.map((id) => ({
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
		sources: pair.sources.map(({ title, ...source }) => {
			const own = typeof title === 'string';
			const shown = own ? title : title[language];
			return {
				...source,
				title: (own ? source.language : language) === 'fr' ? withFrenchSpaces(shown) : shown
			};
		}),
		lab: `${ROUTES.labCompare}?${new URLSearchParams({
			corpus: MAIN_TEXTS.fr,
			layouts: ids.join(','),
			details: ids[0],
			versus: ids[1]
		})}`
	};
}
