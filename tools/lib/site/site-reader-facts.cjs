// tools/lib/site/site-reader-facts.cjs

/**
 * ==============================================================================
 * MODULE: Site Reader Facts
 * DESCRIPTION:
 * The figures behind questions readers ask: what a keyboard in alphabetical
 * order would cost, how much of a text its common words make up, how capitals
 * follow one another, and how many layouts keep Vim's four moves in a line.
 *
 * FEATURES & RATIONALE:
 * 1. codegen-site-data-keys.cjs writes them beside every other figure a page
 *    may quote, so an article holds no number of its own.
 * 2. The alphabetical keyboard moves the 26 letters of a usual layout and
 *    nothing else, so the accents and the punctuation cost the same on both.
 * ==============================================================================
 */

'use strict';

const { distinctLayouts } = require('../layouts/analysis/letter-places.cjs');
const { LETTERS } = require('../layouts/analysis/letter-chance.cjs');
const { capitals, commonWords } = require('../layouts/analysis/text-use.cjs');
const { ANALYZER_ENGINE } = require('./site-analyzer-data.cjs');

const BOARD = 'iso';
/** The usual layout whose letters are put in order, by the text typed on it. */
const IN_ORDER = Object.freeze({ en_wikipedia_1m: 'qwerty', fr_wikipedia_1m: 'azerty' });
const ORDER_MEASURES = Object.freeze(['sfb', 'home_row', 'distance', 'hand_change']);
const ORDER_PAIRS = 3;
/** The numbers of common words an article quotes. */
const COMMON = Object.freeze([10, 100]);
const SHARE_DIGITS = 1;
/** Vim's four moves, and the languages whose layouts are counted. */
const MOVES = Object.freeze([...'hjkl']);
const MOVE_LANGUAGES = Object.freeze(['en', 'fr']);

const rounded = (value, digits) => Number(value.toFixed(digits));

/** A usual layout with its letters in alphabetical order, row after row. */
function inOrder(engine, layout) {
	const { index, x, row } = engine.layoutKeyboard(layout, BOARD);
	const codeOf = (letter) =>
		Object.keys(layout.rows).find((code) => layout.rows[code][0] === letter);
	const codes = LETTERS.map(codeOf);
	const places = [...codes].sort((a, b) => {
		const [first, second] = [index.get(a), index.get(b)];
		return row[first] - row[second] || x[first] - x[second];
	});
	const rows = { ...layout.rows };
	places.forEach((code, i) => (rows[code] = layout.rows[codes[i]]));
	return { ...layout, rows };
}

/** What a keyboard in alphabetical order costs. */
function putAlphabet(put, engine, tables, library) {
	for (const [corpus, id] of Object.entries(IN_ORDER)) {
		const layout = inOrder(engine, library.get(id));
		const { metrics } = engine.analyse(layout, tables[corpus], {});
		for (const measure of ORDER_MEASURES)
			put(
				`alphabet.${corpus}.${measure}`,
				rounded(metrics[measure], engine.metricDigits(measure)),
				measure === 'distance' ? null : '%',
				ANALYZER_ENGINE,
				'alphabet'
			);
		engine
			.bigramMatrix(layout, tables[corpus], {})
			.pairs.filter(({ events }) => events.includes('sfb'))
			.slice(0, ORDER_PAIRS)
			.forEach(({ keys }, rank) =>
				put(
					`alphabet_pairs.${corpus}.pair_${rank + 1}`,
					keys.map((code) => layout.rows[code][0]).join(''),
					null,
					ANALYZER_ENGINE,
					'alphabet_pairs'
				)
			);
	}
}

/** The common words and the capitals of each text. */
function putTexts(put, tables) {
	for (const corpus of Object.keys(IN_ORDER)) {
		const { chars, bigrams, words } = tables[corpus];
		for (const count of COMMON)
			put(
				`common_words.${corpus}.first_${count}`,
				Math.round(commonWords(words, chars[' '], count)),
				'%',
				ANALYZER_ENGINE,
				'common_words'
			);
		for (const [name, value] of Object.entries(capitals(chars, bigrams)))
			put(
				`capitals.${corpus}.${name}`,
				rounded(value, SHARE_DIGITS),
				'%',
				ANALYZER_ENGINE,
				'capitals'
			);
	}
}

/** How many layouts keep the four moves in one row, under one hand. */
function putMoves(put, engine) {
	for (const language of MOVE_LANGUAGES) {
		const layouts = distinctLayouts(
			engine.libraryLayouts().filter((layout) => layout.language === language)
		);
		const inLine = layouts.filter(({ layout, places }) => {
			const { index, hand, row } = engine.layoutKeyboard(layout, BOARD);
			const keys = MOVES.map((letter) => index.get(places[LETTERS.indexOf(letter)]));
			return new Set(keys.map((key) => `${hand[key]} ${row[key]}`)).size === 1;
		});
		put(`moves.${language}.count`, layouts.length, null, ANALYZER_ENGINE, 'moves');
		put(`moves.${language}.in_line`, inLine.length, null, ANALYZER_ENGINE, 'moves');
	}
}

/**
 * Records every fact.
 * @param {(key: string, value: number|string, unit: string|null, source: string,
 *   family: string) => void} put The table's writer.
 * @param {object} engine The analyzer.
 * @param {Record<string, object>} tables The n-gram table of each corpus.
 */
function putReaderFacts(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	putAlphabet(put, engine, tables, library);
	putTexts(put, tables);
	putMoves(put, engine);
}

module.exports = Object.freeze({ putReaderFacts });
