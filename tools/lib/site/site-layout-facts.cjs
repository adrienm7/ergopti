// tools/lib/site/site-layout-facts.cjs

/**
 * ==============================================================================
 * MODULE: Site Layout Facts
 * DESCRIPTION:
 * The figures the Learn articles quote about many layouts at once, and about
 * layouts typing source code: which one is first on each measure, how many none
 * beats, and what programming asks of a few of them.
 *
 * FEATURES & RATIONALE:
 * 1. codegen-site-data-keys.cjs writes them beside every other figure a page
 *    may quote, so an article holds no number of its own.
 * 2. Whether more or less of a measure is better comes from the analyzer.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../repo-paths.cjs');
const { distinctLayouts } = require('../layouts/analysis/letter-places.cjs');
const { ranks } = require('../layouts/analysis/layout-ranks.cjs');
const { ANALYZER_ENGINE } = require('./site-analyzer-data.cjs');

const LAYOUT_LIBRARY = repoPaths.rel('analyzer', 'catalog', 'common', 'layout_library.json');

/** The text the layouts made for each language are ranked on. */
const RANKED = Object.freeze({ en: 'en_wikipedia_1m', fr: 'fr_wikipedia_1m' });
/** What they are ranked by: one measure of each kind of move, and the load of the weakest fingers. */
const RANKED_MEASURES = Object.freeze([
	'sfb',
	'distance',
	'redirect',
	'scissors',
	'lsb',
	'pinky_load'
]);

/** The texts of source code, by the name an article gives each. */
const CODE = Object.freeze({
	javascript: 'code_javascript',
	python: 'code_python',
	rust: 'code_rust'
});
const CODE_LAYOUTS = Object.freeze([
	'azerty',
	'azerty_afnor',
	'bepo',
	'colemak',
	'colemak_dh',
	'dvorak',
	'ergol',
	'ergopti',
	'optimot',
	'qwerty'
]);
const CODE_MEASURES = Object.freeze(['sfb', 'distance', 'modifier_usage']);
const PERCENT = 100;
/** The digits of the share of a program's characters that are neither letters, digits nor blanks. */
const SYMBOL_DIGITS = 1;
const SYMBOL = /[^\p{L}\p{N}\s]/u;

/** The unit of a measure as the site writes it, none for a length. */
const unitOf = (id) => (id === 'distance' ? null : '%');

/** The first layout of a language on each measure, and how many none beats on all. */
function putRanks(put, engine, tables) {
	const measures = RANKED_MEASURES.map((id) => ({ id, better: engine.METRICS[id].better }));
	for (const [language, corpus] of Object.entries(RANKED)) {
		const layouts = distinctLayouts(
			engine.libraryLayouts().filter((layout) => layout.language === language)
		).map(({ layout }) => ({
			name: layout.name,
			metrics: engine.analyse(layout, tables[corpus], {}).metrics
		}));
		const { count, unbeaten, first } = ranks(layouts, measures);
		put(`ranks.${language}.count`, count, null, LAYOUT_LIBRARY, 'ranks');
		put(`ranks.${language}.unbeaten`, unbeaten, null, LAYOUT_LIBRARY, 'ranks');
		for (const [id, { name, value }] of Object.entries(first)) {
			const rounded = Number(value.toFixed(engine.metricDigits(id)));
			put(`first.${language}.${id}.name`, name, null, LAYOUT_LIBRARY, 'first');
			put(`first.${language}.${id}.value`, rounded, unitOf(id), LAYOUT_LIBRARY, 'first');
		}
	}
}

/** What source code is made of, and what it asks of a few layouts. */
function putCode(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	for (const [name, corpus] of Object.entries(CODE)) {
		const chars = Object.entries(tables[corpus].chars);
		const count = (list) => list.reduce((sum, [, times]) => sum + times, 0);
		const symbols = (count(chars.filter(([char]) => SYMBOL.test(char))) / count(chars)) * PERCENT;
		const share = Number(symbols.toFixed(SYMBOL_DIGITS));
		put(`code_symbols.${name}`, share, '%', ANALYZER_ENGINE, 'code_symbols');
		for (const id of CODE_LAYOUTS) {
			const { metrics } = engine.analyse(library.get(id), tables[corpus], {});
			for (const measure of CODE_MEASURES) {
				const value = Number(metrics[measure].toFixed(engine.metricDigits(measure)));
				put(`code.${name}.${id}.${measure}`, value, unitOf(measure), ANALYZER_ENGINE, 'code');
			}
		}
	}
}

/**
 * Records every fact about the layouts.
 * @param {(key: string, value: number|string, unit: string|null, source: string,
 *   family: string) => void} put The table's writer.
 * @param {object} engine The analyzer.
 * @param {Record<string, object>} tables The n-gram table of each corpus, CODE_CORPORA included.
 */
function putLayoutFacts(put, engine, tables) {
	putRanks(put, engine, tables);
	putCode(put, engine, tables);
}

module.exports = Object.freeze({ CODE_CORPORA: Object.values(CODE), putLayoutFacts });
