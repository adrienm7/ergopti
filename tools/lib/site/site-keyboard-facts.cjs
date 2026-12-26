// tools/lib/site/site-keyboard-facts.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Facts
 * DESCRIPTION:
 * The figures the Learn articles quote and draw about single keys: how often a
 * text presses each one, what it types on the usual layouts, the pairs of keys
 * one finger types most, what exchanging two letters makes of a layout, how its
 * vowels and consonants meet and which common words one hand types alone.
 *
 * FEATURES & RATIONALE:
 * 1. codegen-site-data-keys.cjs writes them beside every other figure a page
 *    may quote, so an article holds no number and no key of its own.
 * 2. The usual layouts come from the layout editor's table and the others from
 *    the analyzer's library: nothing is described twice.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const {
	letterPairs,
	oneHandWords,
	pinkyAtRest,
	rolls
} = require('../layouts/analysis/hand-use.cjs');
const { keyUse } = require('../layouts/analysis/key-use.cjs');
const { LETTERS, againstChance } = require('../layouts/analysis/letter-chance.cjs');
const { letterPlaces } = require('../layouts/analysis/letter-places.cjs');
const { loadComposer } = require('../layouts/layout-composer.cjs');
const { ANALYZER_ENGINE } = require('./site-analyzer-data.cjs');

/** The usual layouts the layout editor starts from. */
const REFERENCE_LAYOUTS = repoPaths.rel(
	'editor',
	'src',
	'common',
	'layout_composer',
	'reference_layouts.js'
);

/** The layouts the analyzer imports from other projects. */
const LAYOUT_LIBRARY = repoPaths.rel('analyzer', 'catalog', 'common', 'layout_library.json');

/** The digits of a key's share of the presses, in percent. */
const PRESS_DIGITS = 2;

/** The texts the usual layouts are pressed for: each one in its readers' language. */
const KEY_USE = Object.freeze([
	{ layout: 'azerty', corpus: 'fr_wikipedia_1m' },
	{ layout: 'qwerty', corpus: 'en_wikipedia_1m' }
]);

/** The imported layouts whose characters an article names key by key, beside the reference ones. */
const TYPED_IMPORTS = Object.freeze(['azerty_be', 'qwerty_spanish', 'qwertz', 'qwertz_ch_fr']);

/** How many of its most frequent same-finger pairs each layout lists, by text. */
const SAME_FINGER = Object.freeze({
	fr_wikipedia_1m: { azerty: 5, bepo: 1, ergol: 1, ergopti: 1, optimot: 1 },
	en_wikipedia_1m: { colemak: 1, dvorak: 1, ergopti: 1, qwerty: 5 }
});

/** Two letters an article exchanges on a usual layout, and the measures it quotes then. */
const EXCHANGES = Object.freeze([
	{ letters: 'el', layout: 'azerty', corpus: 'fr_wikipedia_1m', metrics: ['sfb', 'hand_change'] },
	{ letters: 'el', layout: 'qwerty', corpus: 'en_wikipedia_1m', metrics: ['sfb', 'hand_change'] },
	{ letters: 'or', layout: 'azerty', corpus: 'fr_wikipedia_1m', metrics: ['sfb', 'hand_change'] },
	{ letters: 'em', layout: 'qwerty', corpus: 'en_wikipedia_1m', metrics: ['sfb', 'hand_change'] }
]);

/** The layouts whose one-hand words an article counts, and how many it quotes, by text. */
const ONE_HAND = Object.freeze({
	fr_wikipedia_1m: { azerty: 4, bepo: 1, ergol: 4, ergopti: 1, optimot: 1 },
	en_wikipedia_1m: { colemak: 4, dvorak: 1, ergopti: 1, qwerty: 4 }
});
/** The board the usual layouts are thrown at random on, and how each result is written. */
const CHANCE_BOARD = 'iso';
const PLACES_BOARD = 'iso';
/** The languages whose layouts the letters' places are counted on. */
const PLACES_LANGUAGES = Object.freeze(['en', 'fr']);
/** The fingers in the analyzer's order, left hand then right hand. */
const FINGER_NAMES = Object.freeze([
	'pinky',
	'ring',
	'middle',
	'index',
	'thumb',
	'thumb',
	'index',
	'middle',
	'ring',
	'pinky'
]);
const CHANCE_PRINT = Object.freeze({
	distance: { digits: 1, unit: null },
	distance_random: { digits: 1, unit: null },
	same_finger: { digits: 1, unit: '%' },
	same_finger_random: { digits: 1, unit: '%' },
	same_finger_beaten: { digits: 0, unit: '%', family: 'chance_rank' }
});
/** The characters a typing test counts as a word, and the speed an article translates. */
const TEST_WORD = 5;
const GOOD_SPEED = 60;
/** The keys the pinkies rest on. */
const PINKY_REST = Object.freeze({ left: 'KeyA', right: 'Semicolon' });
/** The shortest word that says something about alternation. */
const ONE_HAND_LETTERS = 4;
/** The digits of each share: the words one hand types alone are rare on some layouts. */
const PAIR_DIGITS = 1;
const ONE_HAND_DIGITS = 2;

/** The two first cells of a layout's row, as the keys name them. */
const TYPED_LAYERS = Object.freeze(['base', 'shift']);

/** How often the keys of a usual layout are pressed to type a corpus. */
function putKeyUse(put, reference, tables) {
	const source = REFERENCE_LAYOUTS;
	const rounded = (share) => Number(share.toFixed(PRESS_DIGITS));
	for (const { layout, corpus } of KEY_USE) {
		const { shares, top, missing } = keyUse(reference[layout], tables[corpus].chars);
		const putShare = (name, share) =>
			put(`key_use.${layout}.${corpus}.${name}`, rounded(share), '%', source, 'key_use');
		for (const [key, share] of Object.entries(shares)) putShare(key, share);
		putShare('top', top);
		putShare('missing', missing);
	}
}

/** The most frequent pairs one finger types. */
function putSameFinger(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	const digits = engine.metricDigits('sfb');
	for (const [corpus, counts] of Object.entries(SAME_FINGER))
		for (const [id, count] of Object.entries(counts)) {
			const layout = library.get(id);
			engine
				.bigramMatrix(layout, tables[corpus], {})
				.pairs.filter(({ events }) => events.includes('sfb'))
				.slice(0, count)
				.forEach(({ keys, share }, rank) => {
					const name = `same_finger.${id}.${corpus}`;
					const letters = keys.map((code) => layout.rows[code][0]);
					if (letters.some((letter) => typeof letter !== 'string'))
						throw new Error(`${name}: a dead key among its first pairs has no letter to quote`);
					put(`${name}.pair_${rank + 1}`, letters.join(''), null, ANALYZER_ENGINE, 'same_finger');
					const rounded = Number(share.toFixed(digits));
					put(`${name}.share_${rank + 1}`, rounded, '%', ANALYZER_ENGINE, 'same_finger');
				});
		}
}

/** What a layout becomes once two of its letters have exchanged their keys. */
function putExchanges(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	for (const { letters, layout: id, corpus, metrics: quoted } of EXCHANGES) {
		const { rows, ...layout } = library.get(id);
		const [first, second] = [...letters].map((letter) =>
			Object.keys(rows).find((code) => rows[code][0] === letter)
		);
		const exchanged = { ...rows, [first]: rows[second], [second]: rows[first] };
		const { metrics } = engine.analyse({ ...layout, rows: exchanged }, tables[corpus], {});
		for (const metric of quoted)
			put(
				`exchange.${letters}.${id}.${corpus}.${metric}`,
				Number(metrics[metric].toFixed(engine.metricDigits(metric))),
				'%',
				ANALYZER_ENGINE,
				'exchange'
			);
	}
}

/** Where the layouts made for a language put each letter. */
function putLetterPlaces(put, engine) {
	const boards = new Map();
	const fingerOf = (layout, code) => {
		if (!boards.has(layout)) boards.set(layout, engine.layoutKeyboard(layout, PLACES_BOARD));
		const board = boards.get(layout);
		return FINGER_NAMES[board.finger[board.index.get(code)] % FINGER_NAMES.length];
	};
	for (const language of PLACES_LANGUAGES) {
		const { count, letters } = letterPlaces(
			engine.libraryLayouts().filter((layout) => layout.language === language),
			fingerOf
		);
		put(`letters.${language}.count`, count, null, LAYOUT_LIBRARY, 'letters');
		for (const [letter, place] of Object.entries(letters)) {
			const name = `letters.${language}.${letter}`;
			put(`${name}.resting`, Math.round(place.resting), '%', LAYOUT_LIBRARY, 'letters');
			put(`${name}.finger`, place.finger, null, LAYOUT_LIBRARY, 'letters');
			put(`${name}.finger_share`, Math.round(place.finger_share), '%', LAYOUT_LIBRARY, 'letters');
		}
	}
}

/** How many characters a word of a text takes, the space after it included. */
function putWordLength(put, tables) {
	for (const corpus of Object.keys(ONE_HAND)) {
		const { chars } = tables[corpus];
		const total = Object.values(chars).reduce((sum, count) => sum + count, 0);
		const length = Number((total / chars[' ']).toFixed(PAIR_DIGITS));
		put(`word_length.${corpus}`, length, null, ANALYZER_ENGINE, 'word_length');
		const words = Math.round((GOOD_SPEED * TEST_WORD) / (total / chars[' ']));
		put(`real_words.${corpus}`, words, null, ANALYZER_ENGINE, 'real_words');
	}
}

/** The usual layouts' letters beside the same letters at random. */
function putChance(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	for (const { layout: id, corpus } of KEY_USE) {
		const layout = library.get(id);
		const board = engine.layoutKeyboard(layout, CHANCE_BOARD);
		const keys = LETTERS.map((letter) => {
			const key = board.index.get(
				Object.keys(layout.rows).find((code) => layout.rows[code][0] === letter)
			);
			return { x: board.x[key], y: board.y[key], finger: board.finger[key] };
		});
		for (const [name, value] of Object.entries(againstChance(keys, tables[corpus].bigrams))) {
			const { digits, unit, family = 'chance' } = CHANCE_PRINT[name];
			const rounded = Number(value.toFixed(digits));
			put(`${family}.${id}.${corpus}.${name}`, rounded, unit, ANALYZER_ENGINE, family);
		}
	}
}

/**
 * The keys a layout presses for each character of a text, none for one it lacks. The
 * characters are traced together, a line each: the analyzer compiles the layout once a trace.
 */
function keysByChar(engine, layout, chars) {
	const trace = engine.traceText(layout, Object.keys(chars).join('\n'), {});
	return new Map(trace.chars.map(({ char, keys }) => [char, keys.map((key) => trace.keys[key])]));
}

/** How a text's vowels and consonants meet, the common words one hand types alone, the rolls, the pinkies. */
function putHands(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	for (const [corpus, layouts] of Object.entries(ONE_HAND)) {
		for (const [kind, share] of Object.entries(letterPairs(tables[corpus].bigrams)))
			put(
				`letter_pairs.${corpus}.${kind}`,
				Number(share.toFixed(PAIR_DIGITS)),
				'%',
				ANALYZER_ENGINE,
				'letter_pairs'
			);
		for (const [id, count] of Object.entries(layouts)) {
			const typed = keysByChar(engine, library.get(id), tables[corpus].chars);
			const trace = (word) => [...word].flatMap((char) => typed.get(char));
			const { share, words } = oneHandWords(trace, tables[corpus].words, ONE_HAND_LETTERS);
			const { pairs } = engine.bigramMatrix(library.get(id), tables[corpus], {});
			for (const [kind, value] of Object.entries(rolls(pairs)))
				put(
					`rolls.${id}.${corpus}.${kind}`,
					Number(value.toFixed(PAIR_DIGITS)),
					'%',
					ANALYZER_ENGINE,
					'rolls'
				);
			const layout = library.get(id);
			const resting = Object.values(PINKY_REST);
			const keysOf = (char) => typed.get(char);
			put(
				`pinky.${id}.${corpus}.rest`,
				Math.round(pinkyAtRest(keysOf, tables[corpus].chars, resting)),
				'%',
				ANALYZER_ENGINE,
				'pinky'
			);
			const name = `one_hand.${id}.${corpus}`;
			put(
				`${name}.share`,
				Number(share.toFixed(ONE_HAND_DIGITS)),
				'%',
				ANALYZER_ENGINE,
				'one_hand'
			);
			words
				.slice(0, count)
				.forEach((word, rank) =>
					put(`${name}.word_${rank + 1}`, word, null, ANALYZER_ENGINE, 'one_hand')
				);
		}
	}
}

/** What the keys of the layouts an article compares type alone and with Shift. */
function putTyped(put, reference) {
	const library = JSON.parse(
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, LAYOUT_LIBRARY), 'utf8')
	).layouts;
	const imported = TYPED_IMPORTS.map((id) => {
		const layout = library.find((candidate) => candidate.id === id);
		if (!layout) throw new Error(`the layout library has no ${id}`);
		return [id, layout.rows, LAYOUT_LIBRARY];
	});
	const usual = Object.entries(reference).map(([id, { rows }]) => [id, rows, REFERENCE_LAYOUTS]);
	for (const [id, rows, source] of [...usual, ...imported])
		for (const [code, row] of Object.entries(rows))
			TYPED_LAYERS.forEach((layer, cell) => {
				if (typeof row[cell] === 'string')
					put(`typed.${id}.${code}.${layer}`, row[cell], null, source, `typed.${id}`);
				// A dead key types nothing alone: the sign its keycap bears, under a name that says so.
				else if (row[cell] && reference[id])
					put(
						`typed.${id}.${code}.${layer}_dead`,
						reference[id].dead[row[cell].dead].terminator,
						null,
						source,
						`typed.${id}`
					);
			});
}

/**
 * Records every keyboard fact.
 * @param {(key: string, value: number|string, unit: string|null, source: string,
 *   family: string) => void} put The table's writer.
 * @param {object} engine The analyzer.
 * @param {Record<string, object>} tables The n-gram table of each corpus.
 */
function putKeyboardFacts(put, engine, tables) {
	const { REFERENCE } = loadComposer();
	putKeyUse(put, REFERENCE, tables);
	putTyped(put, REFERENCE);
	putSameFinger(put, engine, tables);
	putExchanges(put, engine, tables);
	putHands(put, engine, tables);
	putChance(put, engine, tables);
	putLetterPlaces(put, engine);
	putWordLength(put, tables);
}

module.exports = Object.freeze({ putKeyboardFacts });
