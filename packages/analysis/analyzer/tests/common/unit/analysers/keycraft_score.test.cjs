// packages/analysis/analyzer/tests/common/unit/analysers/keycraft_score.test.cjs

/**
 * ==============================================================================
 * MODULE: keycraft Score
 * DESCRIPTION:
 * keycraft's score of a layout (analyser scores documentation,
 * « keycraft »): the sum of weight x (metric - median) / IQR over its weighted
 * metrics, the statistics it takes over its reference layouts, the grid it
 * reads each board and fingering on, and the user's finger model.
 *
 * WHAT IS CHECKED:
 * 1. The sum, a zero IQR left out, shipped statistics read and incomplete
 *    ones refused.
 * 2. Median and quartiles over 4, 5 and 6 reference layouts; refused ones.
 * 3. Row-staggered, angle and ortholinear grids, ISO and ANSI.
 * 4. A character on a key, and the « custom » fingering.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { layoutOf, near } = require('../lib/analysis_scores_layouts.cjs');

const check = createChecks('analysers: keycraft_score');
const { scores: S, data } = loadAnalysis();
const { model } = data.analysers.keycraft;

const EXPOSED = ['SFB', 'LSB', 'FSB', 'HSB', 'H0', 'H1', 'F0', 'F4', 'FLD', 'POH'];

// ===========================
// ======= 1/ Helpers ========
// ===========================

/**
 * Count tables with shipped statistics of 0 medians and unit ranges, so that
 * the score reads the layout's metrics alone.
 * @param {object} tables - chars, bigrams, trigrams.
 * @param {object} [medians] - Metric to median.
 * @param {object} [iqrs] - Metric to range.
 * @returns {object} A fresh corpus.
 */
function corpus(tables, medians = {}, iqrs = {}) {
	const names = Object.keys(model.weights);
	return {
		chars: {},
		bigrams: {},
		trigrams: {},
		...tables,
		references: {
			keycraft: {
				medians: { ...Object.fromEntries(names.map((n) => [n, 0])), ...medians },
				iqrs: { ...Object.fromEntries(names.map((n) => [n, 1])), ...iqrs }
			}
		}
	};
}

/**
 * The keycraft parts of one layout, the metrics a test needs weighted 1.
 * @param {object} chars - Physical key to base cell.
 * @param {object} tables - Corpus tables.
 * @param {object} [options] - score() options.
 * @param {object} [more] - Other layout fields.
 * @returns {object} The parts.
 */
function parts(chars, tables, options, more) {
	model.weights = Object.fromEntries(EXPOSED.map((n) => [n, 1]));
	return S.score('keycraft', layoutOf(chars, more), corpus(tables), options).parts;
}

// One corpus with H0 = 75 (« a » left 3, « j » right 1), and layouts of it.
const HAND_CORPUS = { chars: { a: 3, j: 1 } };
const HAND_KEYS = { KeyA: 'a', KeyJ: 'j' };

// =============================
// ======= 2/ The score ========
// =============================

check('the score sums weight x (metric - median) / IQR, a zero range left out', () => {
	model.weights = { H0: -3, H1: 5, POH: 7 };
	const result = S.score(
		'keycraft',
		layoutOf(HAND_KEYS),
		corpus(HAND_CORPUS, { H0: 55, H1: 5, POH: 9 }, { H0: 4, H1: 10, POH: 0 })
	);
	assert.deepStrictEqual(result.parts, { H0: 75, H1: 25, POH: 0 });
	// -3 * (75 - 55) / 4 + 5 * (25 - 5) / 10; POH's range is 0.
	near(result.value, -5);
	assert.equal(result.better, 'higher');
});

check('statistics that lack a weighted metric are refused', () => {
	model.weights = { H0: 1 };
	for (const references of [
		{ medians: {}, iqrs: { H0: 1 } },
		{ medians: { H0: 1 }, iqrs: {} }
	])
		assert.throws(
			() =>
				S.score('keycraft', layoutOf(HAND_KEYS), {
					...corpus(HAND_CORPUS),
					references: { keycraft: references }
				}),
			{ message: 'analyser_scores: keycraft has no reference for H0' }
		);
});

// ======================================
// ======= 3/ Reference layouts =========
// ======================================

// Characters a b c d weigh 10, 20, 30 and 40 %: the characters put on the left
// hand set H0. Keys 13 to 16 are on the left, 18 to 21 on the right.
const QUARTERS = { chars: { a: 10, b: 20, c: 30, d: 40 }, bigrams: {}, trigrams: {} };

/**
 * A reference layout typing the given characters with the left hand.
 * @param {string} left - Characters on the left hand.
 * @returns {object} The reference layout.
 */
function reference(left) {
	const keys = Array.from({ length: 42 }, () => ' ');
	let l = 13;
	let r = 18;
	for (const c of 'abcd') keys[left.includes(c) ? l++ : r++] = c;
	return { name: left, type: 'rowstag', keys: keys.join('') };
}

// H0 of each: 0, 10, 30, 60, 90, 100.
const BY_H0 = { 0: '', 10: 'a', 30: 'c', 60: 'bd', 90: 'bcd', 100: 'abcd' };

check('median and quartiles of the reference layouts, in numeric order', () => {
	model.weights = { H0: 1 };
	// [values as given, median, Q3 - Q1]
	const cases = [
		// Sorted 10 30 60 100: median 45, halves (10 30) and (60 100).
		[[100, 10, 60, 30], 45, 60],
		// Sorted 0 10 30 60 100: median 30, halves (0 10) and (60 100).
		[[100, 10, 60, 0, 30], 30, 75],
		// Sorted 0 10 30 60 90 100: median 45, halves of three, 10 and 90.
		[[100, 10, 60, 0, 30, 90], 45, 80]
	];
	for (const [values, median, iqr] of cases) {
		model.reference_layouts = values.map((v) => reference(BY_H0[v]));
		const got = S.referenceTables({ ...QUARTERS }).keycraft;
		near(got.medians.H0, median, `median of ${values}`);
		near(got.iqrs.H0, iqr, `IQR of ${values}`);
	}
});

check('without shipped statistics the reference layouts give them', () => {
	model.weights = { H0: 2 };
	model.reference_layouts = [100, 10, 60, 30].map((v) => reference(BY_H0[v]));
	// The layout scores H0 = 60: 2 * (60 - 45) / 60.
	const chars = { KeyA: 'b', KeyS: 'd', KeyJ: 'a', KeyK: 'c' };
	for (const extra of [{}, { references: {} }]) {
		const result = S.score('keycraft', layoutOf(chars), { ...QUARTERS, ...extra });
		near(result.value, 0.5);
	}
});

check('an unknown geometry or a layout that is not 42 keys is refused', () => {
	model.weights = { H0: 1 };
	model.reference_layouts = [{ ...reference('a'), name: 'odd', type: 'split' }];
	assert.throws(() => S.referenceTables({ ...QUARTERS }), {
		message: 'analyser_scores: keycraft layout odd type split'
	});
	for (const length of [41, 43]) {
		model.reference_layouts = [{ name: 'x', type: 'ortho', keys: 'a'.repeat(length) }];
		assert.throws(() => S.referenceTables({ ...QUARTERS }), {
			message: `analyser_scores: a keycraft reference layout has ${length} keys`
		});
	}
});

// ==================================
// ======= 4/ Boards and keys =======
// ==================================

// X types a fixed bottom-row stretch with Q on the staggered board only; Z is
// on A's finger except under the angle fingering.
const BOARD_KEYS = { KeyQ: 'q', KeyX: 'x', KeyA: 'a', KeyZ: 'z' };
const BOARD_TABLES = { chars: { q: 1, x: 1, a: 1, z: 1 }, bigrams: { qx: 1, az: 3 } };

check('the board and the angle mod choose the grid', () => {
	// [keyboard, layout fingering, LSB, SFB]
	const cases = [
		['iso', 'standard', 25, 75],
		['ansi', 'standard', 25, 75],
		['iso', 'angle', 0, 0],
		['iso_angle', 'standard', 0, 0],
		['ortho', 'standard', 0, 75],
		['ortho', 'angle', 0, 75]
	];
	for (const [keyboard, fingering, lsb, sfb] of cases) {
		const got = parts(BOARD_KEYS, BOARD_TABLES, { keyboard }, { fingering });
		near(got.LSB, lsb, `${keyboard} ${fingering} LSB`);
		near(got.SFB, sfb, `${keyboard} ${fingering} SFB`);
	}
});

check('the key left of Z exists on ISO only', () => {
	const keys = { IntlBackslash: 'a', KeyJ: 'j' };
	near(parts(keys, HAND_CORPUS, { keyboard: 'iso' }).H0, 75);
	near(parts(keys, HAND_CORPUS, { keyboard: 'ansi' }).H0, 0);
});

check('a key types its base character, lower-cased, when it is one character', () => {
	const got = parts(
		{ KeyA: 'A', KeyS: 'th', KeyD: { dead: 'x' }, KeyJ: 'j' },
		{ chars: { a: 3, j: 1, t: 4 } }
	);
	near(got.H0, 75);
	near(got.H1, 25);
});

// ======================================
// ======= 5/ Custom fingering ==========
// ======================================

/**
 * @param {object} fingers - Physical key to finger id.
 * @returns {object} score() options with the user's finger model.
 */
function custom(fingers) {
	return { fingering: 'custom', profile: { fingers } };
}

check('a custom finger moves a key, its hand with it', () => {
	const keys = { KeyA: 'a', KeyW: 'w' };
	const tables = { chars: { a: 3, w: 1 }, bigrams: { aw: 1 } };
	near(parts(keys, tables, custom({ KeyW: 'lp' })).SFB, 100);
	near(parts(keys, tables, custom({ KeyW: 'ri' })).H1, 25);
	// The same profile leaves the official fingering alone.
	const official = parts(keys, tables, { profile: { fingers: { KeyW: 'lp' } } });
	near(official.SFB, 0);
	near(official.H0, 100);
});

check('a custom thumb on a letter key loads the thumb', () => {
	const got = parts({ KeyA: 'a', KeyB: 'b' }, { chars: { a: 3, b: 1 } }, custom({ KeyB: 'lt' }));
	near(got.F4, 25);
	// The pinky's 75 is 68 above its target; the thumb's target is 0; the other
	// targets are missed whole, the right pinky's not penalised.
	near(got.FLD, 68 + 25 + 10 + 16 + 17 + 17 + 16 + 10);
});

check('a custom pinky on a key without a penalty costs none', () => {
	const got = parts({ KeyE: 'e' }, { chars: { e: 1 } }, custom({ KeyE: 'lp' }));
	near(got.POH, 0);
	near(got.F0, 100);
});

check('a penalty key given to another finger costs no penalty', () => {
	near(parts({ KeyQ: 'q' }, { chars: { q: 1 } }).POH, 150);
	near(parts({ KeyQ: 'q' }, { chars: { q: 1 } }, custom({ KeyQ: 'lr' })).POH, 0);
});

check('scissors and half scissors through keys the user re-fingers', () => {
	// [keys, profile, FSB, HSB]: the first or second key of each pair block is
	// one keycraft's own fingering never pairs.
	const cases = [
		[{ KeyB: 'a', KeyQ: 'b' }, { KeyB: 'lm' }, 100, 0],
		[{ KeyG: 'a', KeyQ: 'b' }, { KeyG: 'lm' }, 0, 100],
		[{ Quote: 'a', KeyP: 'b' }, { Quote: 'rm' }, 0, 100]
	];
	for (const [keys, fingers, fsb, hsb] of cases) {
		const got = parts(keys, { chars: { a: 1, b: 1 }, bigrams: { ab: 1 } }, custom(fingers));
		near(got.FSB, fsb, JSON.stringify(keys));
		near(got.HSB, hsb, JSON.stringify(keys));
	}
});
