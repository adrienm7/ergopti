// packages/analysis/analyzer/tests/common/unit/reports/words.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Words Gate
 * DESCRIPTION:
 * The word table of a text (countWords, wordTable, wordsFromText), the effort of
 * each word on a layout (wordEfforts), its spread (effortDistribution) and the
 * words behind a key sequence (wordsWithKeys).
 *
 * WHAT IS CHECKED:
 * 1. Words are runs of letters and marks in lower case, one-character ones
 *    dropped, ranked by count then code point, cut to WORD_TABLE_SIZE.
 * 2. Effort is weight x value of the word's own key stream, worked by hand.
 * 3. Distribution ranges, shares and refusals.
 * 4. Words holding two or three keys in a row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { near, layoutOf, onlyWeights } = require('../lib/analysis_reports_fixtures.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: words');

const MM_PER_UNIT = 19.05;
// ISO key centres: F (5.25, 3), R (5, 2), V (5.75, 4) in key units.
const F_TO_R_MM = Math.hypot(0.25, 1) * MM_PER_UNIT;
const F_TO_V_MM = Math.hypot(0.5, 1) * MM_PER_UNIT;
const R_TO_V_MM = Math.hypot(0.75, 2) * MM_PER_UNIT;

// =============================
// ======= 1/ Word table =======
// =============================

check('words: letters and marks, lower case, no single character', () => {
	const counts = engine.countWords("L'homme Été-là 42 a été, e\u0301te\u0301");
	assert.deepEqual(counts, { homme: 1, été: 2, là: 1, 'e\u0301te\u0301': 1 });
});

check('words: a count adds into the given table, own keys only', () => {
	const into = engine.countWords('constructor ab', 3);
	assert.deepEqual(into, { constructor: 3, ab: 3 });
	assert.equal(engine.countWords('AB', 2, into), into);
	assert.deepEqual(into, { constructor: 3, ab: 5 });
	assert.deepEqual(engine.countWords('ab', 0.5), { ab: 0.5 });
});

check('words: a text or a count that is not one is refused', () => {
	for (const text of [undefined, 42, ['ab']])
		assert.throws(() => engine.countWords(text), {
			message: 'layout_analysis: countWords needs a text'
		});
	for (const n of [0, -1, Number.NaN, Infinity, null])
		assert.throws(() => engine.countWords('ab', n), {
			message: 'layout_analysis: countWords needs a positive count'
		});
});

check('word table: most frequent first, ties by code point', () => {
	// z (U+007A) sorts before é (U+00E9) by code point, not by locale.
	const table = engine.wordTable({ été: 2, zz: 2, ab: 5, ac: 2, aa: 1 });
	assert.deepEqual(Object.keys(table), ['ab', 'ac', 'zz', 'été', 'aa']);
	assert.deepEqual(Object.keys(engine.wordTable({ ac: 1, ab: 1 })), ['ab', 'ac']);
	assert.equal(table.ab, 5);
	// Ties keep that order whatever order the counts were made in.
	assert.deepEqual(Object.keys(engine.wordTable({ ab: 1, ac: 1, ad: 1 })), ['ab', 'ac', 'ad']);
	assert.deepEqual(Object.keys(engine.wordTable({ ad: 1, ab: 1, ac: 1 })), ['ab', 'ac', 'ad']);
});

check('word table: bounded to WORD_TABLE_SIZE, the rarest dropped', () => {
	const counts = {};
	for (let i = 0; i <= engine.WORD_TABLE_SIZE; i++) counts[`w${i}`] = i + 1;
	const table = engine.wordTable(counts);
	assert.equal(Object.keys(table).length, engine.WORD_TABLE_SIZE);
	assert.equal('w0' in table, false);
	assert.equal('w1' in table, true);
});

check('words of a text: its counted words, ranked', () => {
	assert.deepEqual(Object.entries(engine.wordsFromText('bb aa cc cc')), [
		['cc', 2],
		['aa', 1],
		['bb', 1]
	]);
});

// ==================================
// ======= 2/ Effort per word =======
// ==================================

const LAYOUT = layoutOf({
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyR: 'r',
	KeyV: 'v',
	KeyJ: 'j'
});

const effortOf = (word, options) =>
	engine.wordEfforts(LAYOUT, [[word, 1]], { keyboard: 'iso', ...options }).words[0];

check('effort: an SFB is weighed by its share and its grade', () => {
	// « fr » has one key bigram, a same-finger one spanning one row.
	const result = effortOf('fr', {
		weights: onlyWeights(engine, { sfb: 5 }),
		grades: { sfb: { one_row: 3 } }
	});
	near(result.parts.sfb, 5 * 100 * 3, 'graded sfb');
	near(result.effort, 1500, 'effort');
});

check('effort: travel per character, graded by finger', () => {
	// f rests on its home key, r is F_TO_R_MM away: half that per character.
	const weights = onlyWeights(engine, { distance: 2 });
	near(effortOf('fr', { weights }).parts.distance, (2 * F_TO_R_MM) / 2, 'distance');
	const graded = effortOf('fr', { weights, grades: { distance: { index: 3 } } });
	near(graded.parts.distance, (2 * 3 * F_TO_R_MM) / 2, 'index travel tripled');
});

check('effort: travel per character when every finger grades alike', () => {
	const even = { pinky: 3, ring: 3, middle: 3, index: 3, thumb: 3 };
	const result = effortOf('fr', {
		weights: onlyWeights(engine, { distance: 1 }),
		grades: { distance: even }
	});
	near(result.parts.distance, (3 * F_TO_R_MM) / 2, 'distance');
});

check('effort: the same-finger travel counts SFBs and half the skipgrams', () => {
	const weights = onlyWeights(engine, { sfb_distance: 1 });
	// Two SFBs (r to f, f to v) over two bigrams, one SFS (r to v) over one trigram.
	const expected = (100 * (F_TO_R_MM + F_TO_V_MM)) / 2 + 0.5 * 100 * R_TO_V_MM;
	near(effortOf('rfv', { weights }).parts.sfb_distance, expected, 'sfb_distance');
});

check('effort: trigram events are shares of the trigrams', () => {
	const weights = onlyWeights(engine, { sfs: 2, redirect: 3, redirect_bad: 7 });
	// r f v: one trigram, first and last keys on the index finger.
	near(effortOf('rfv', { weights }).parts.sfs, 200, 'sfs');
	// a f s: pinky, index, ring, a change of direction with an index finger.
	const redirect = effortOf('afs', { weights });
	near(redirect.parts.redirect, 300, 'redirect');
	near(redirect.parts.redirect_bad, 0, 'not bad');
	near(redirect.effort, 300, 'effort');
	// s a d: no index finger.
	near(effortOf('sad', { weights }).parts.redirect_bad, 700, 'bad redirect');
	// A word too short for a trigram pays nothing for them.
	near(effortOf('fj', { weights }).effort, 0, 'no trigram');
});

check('effort: a word without a key pair costs only its travel, never NaN', () => {
	const result = effortOf('r', {
		weights: onlyWeights(engine, { sfb: 5, sfb_distance: 1, distance: 1 })
	});
	near(result.parts.sfb, 0, 'sfb');
	near(result.parts.sfb_distance, 0, 'sfb_distance');
	near(result.effort, F_TO_R_MM, 'effort');
});

check('effort: hardest first, then most frequent, then alphabetical', () => {
	const weights = onlyWeights(engine, { sfb: 1 });
	const words = { fj: 1, jf: 4, aj: 4, fr: 2 };
	const result = engine.wordEfforts(LAYOUT, words, { weights });
	assert.deepEqual(
		result.words.map((w) => w.word),
		['fr', 'aj', 'jf', 'fj']
	);
	assert.deepEqual(
		result.words.map((w) => w.count),
		[2, 4, 4, 1]
	);
	// Only « fr » costs, 100 points twice over eleven occurrences.
	near(result.mean, 200 / 11, 'mean');
	// The same words given the other way round keep the same order.
	const reversed = engine.wordEfforts(LAYOUT, Object.entries(words).reverse(), { weights });
	assert.deepEqual(
		reversed.words.map((w) => w.word),
		['fr', 'aj', 'jf', 'fj']
	);
});

check('effort: ties stay alphabetical from any input order', () => {
	const weights = onlyWeights(engine, { sfb: 1 });
	for (const words of [
		['fj', 'aj', 'jf'],
		['jf', 'fj', 'aj'],
		['aj', 'fj', 'jf']
	]) {
		const result = engine.wordEfforts(
			LAYOUT,
			words.map((word) => [word, 1]),
			{ weights }
		);
		assert.deepEqual(
			result.words.map((w) => w.word),
			['aj', 'fj', 'jf']
		);
	}
});

check('effort: a word the layout cannot type is listed apart', () => {
	const result = engine.wordEfforts(LAYOUT, { fz: 3, fj: 1 });
	assert.deepEqual(result.unsupported, [{ word: 'fz', count: 3 }]);
	assert.deepEqual(
		result.words.map((w) => w.word),
		['fj']
	);
});

check('effort: no words at all', () => {
	for (const words of [undefined, null, {}, []])
		assert.deepEqual(engine.wordEfforts(LAYOUT, words), { words: [], unsupported: [], mean: 0 });
});

check('effort: invalid words and counts are refused', () => {
	for (const [word, shown] of [
		[5, '5'],
		['', '""'],
		['a\nb', '"a\\nb"'],
		['a\rb', '"a\\rb"'],
		['a\tb', '"a\\tb"']
	])
		assert.throws(() => engine.wordEfforts(LAYOUT, [[word, 1]]), {
			message: `layout_analysis: ${shown} is not a word`
		});
	for (const count of [0, -2, Number.NaN, Infinity])
		assert.throws(() => engine.wordEfforts(LAYOUT, [['fr', count]]), {
			message: 'layout_analysis: the word fr needs a positive count'
		});
});

check('effort: the typing mode, keyboard and profile reach the measure', () => {
	const twice = layoutOf({ KeyR: 'r', KeyF: 'x', KeyJ: 'x' });
	const weights = onlyWeights(engine, { sfb: 1 });
	const best = engine.wordEfforts(twice, { rx: 1 }, { weights });
	const fixed = engine.wordEfforts(twice, { rx: 1 }, { weights, typing: 'fixed' });
	near(best.words[0].effort, 0, 'other hand');
	near(fixed.words[0].effort, 100, 'same finger');
	const moved = engine.wordEfforts(
		twice,
		{ rx: 1 },
		{ weights, typing: 'fixed', profile: { fingers: { KeyR: 'lm' } } }
	);
	near(moved.words[0].effort, 0, 'r moved to the middle finger');
});

// ====================================
// ======= 3/ Effort spread ===========
// ====================================

const WORDS = [
	{ effort: 0, count: 1 },
	{ effort: 5, count: 2 },
	{ effort: 10, count: 3 },
	{ effort: 2.5, count: 2 }
];

check('distribution: equal ranges, the hardest word in the last', () => {
	assert.deepEqual(engine.effortDistribution(WORDS, 4), [
		{ from: 0, to: 2.5, count: 1, words: 1, share: 12.5 },
		{ from: 2.5, to: 5, count: 2, words: 1, share: 25 },
		{ from: 5, to: 7.5, count: 2, words: 1, share: 25 },
		{ from: 7.5, to: 10, count: 3, words: 1, share: 37.5 }
	]);
	assert.deepEqual(engine.effortDistribution(WORDS, 1), [
		{ from: 0, to: 10, count: 8, words: 4, share: 100 }
	]);
});

check('distribution: the last range ends on the maximum exactly', () => {
	// 49 x (1 / 49) is just under 1 in floating point.
	const bins = engine.effortDistribution([{ effort: 1, count: 1 }], 49);
	assert.equal(bins[48].to, 1);
	assert.equal(bins[48].count, 1);
});

check('distribution: nothing to spread', () => {
	assert.deepEqual(engine.effortDistribution([], 2), [
		{ from: 0, to: 0, count: 0, words: 0, share: 0 },
		{ from: 0, to: 0, count: 0, words: 0, share: 0 }
	]);
	const flat = engine.effortDistribution([{ effort: 0, count: 4 }], 3);
	assert.deepEqual(
		flat.map((bin) => bin.count),
		[4, 0, 0]
	);
});

check('distribution: a number of ranges that is not a positive integer is refused', () => {
	for (const bins of [0, -1, 1.5, Number.NaN, '3'])
		assert.throws(() => engine.effortDistribution(WORDS, bins), {
			message: 'layout_analysis: effortDistribution needs a positive integer of bins'
		});
});

// ======================================
// ======= 4/ Words with keys ===========
// ======================================

const FOUND_WORDS = { frv: 2, rfr: 5, afr: 2, fr: 1, frz: 9, jj: 4, vfr: 3 };

check('words with keys: in a row, most frequent first, ties alphabetical', () => {
	const result = engine.wordsWithKeys(LAYOUT, FOUND_WORDS, ['KeyF', 'KeyR']);
	assert.deepEqual(result, {
		words: [
			{ word: 'rfr', count: 5 },
			{ word: 'vfr', count: 3 },
			{ word: 'afr', count: 2 },
			{ word: 'frv', count: 2 },
			{ word: 'fr', count: 1 }
		],
		occurrences: 13
	});
});

check('words with keys: three codes, an array of pairs, a limit', () => {
	const list = Object.entries(FOUND_WORDS).reverse();
	const triple = engine.wordsWithKeys(LAYOUT, list, ['KeyR', 'KeyF', 'KeyR']);
	assert.deepEqual(triple, { words: [{ word: 'rfr', count: 5 }], occurrences: 5 });
	const limited = engine.wordsWithKeys(LAYOUT, list, ['KeyF', 'KeyR'], { limit: 2 });
	assert.deepEqual(
		limited.words.map((w) => w.word),
		['rfr', 'vfr']
	);
	// The total still counts every word found.
	assert.equal(limited.occurrences, 13);
	assert.deepEqual(engine.wordsWithKeys(LAYOUT, null, ['KeyF', 'KeyR']), {
		words: [],
		occurrences: 0
	});
});

check('words with keys: the codes are checked against the board', () => {
	for (const codes of [undefined, 'KeyF', [], ['KeyF']])
		assert.throws(() => engine.wordsWithKeys(LAYOUT, FOUND_WORDS, codes), {
			message: 'layout_analysis: wordsWithKeys needs at least two key codes'
		});
	assert.throws(() => engine.wordsWithKeys(LAYOUT, FOUND_WORDS, ['KeyF', 'Nope']), {
		message: 'layout_analysis: the board has no key Nope'
	});
	// ANSI has no key left of Z.
	const codes = ['IntlBackslash', 'KeyF'];
	assert.deepEqual(engine.wordsWithKeys(LAYOUT, {}, codes).words, []);
	assert.throws(() => engine.wordsWithKeys(LAYOUT, {}, codes, { keyboard: 'ansi' }), {
		message: 'layout_analysis: the board has no key IntlBackslash'
	});
});
