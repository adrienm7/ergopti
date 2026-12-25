// packages/analysis/analyzer/tests/common/unit/reports/bigram_matrix.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Bigram Matrix Gate
 * DESCRIPTION:
 * bigramMatrix() lists every key pair a layout makes on a corpus with its share,
 * the counters the stream visitor raises for it and the score points it gains or
 * costs. This gate holds it to values worked by hand on a tiny QWERTY subset.
 *
 * WHAT IS CHECKED:
 * 1. Order (most frequent pair first, ties by board order; busiest key first),
 *    shares over the counted pairs, pairs with the space left out, thumb SFBs in.
 * 2. Events and points: sign, weight, grade of the SFB and row jump, travel.
 * 3. The keyboard, profile and typing options reach the measure.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { near, layoutOf, tables, onlyWeights } = require('../lib/analysis_reports_fixtures.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: bigram_matrix');

// ISO key centres in key units (KeyF 5.25/3, KeyR 5/2) times the key pitch.
const MM_PER_UNIT = 19.05;
const F_TO_R_MM = Math.hypot(0.25, 1) * MM_PER_UNIT;

// =============================
// ======= 1/ Fixtures =========
// =============================

const BASE = layoutOf({
	KeyA: 'a',
	KeyS: 's',
	KeyF: 'f',
	KeyR: 'r',
	KeyC: 'c',
	KeyJ: 'j',
	Space: ' '
});

const CORPUS = tables({ fr: 6, as: 4, rc: 4, fj: 3, ff: 2, 'a ': 5, ' f': 5 });
// The pairs without the space: 6 + 4 + 4 + 3 + 2.
const TOTAL = 19;

const codes = (pair) => pair.keys.join('>');
const byCodes = (result) => Object.fromEntries(result.pairs.map((pair) => [codes(pair), pair]));

// ======================================
// ======= 2/ Order and shares ==========
// ======================================

check('pairs most frequent first, ties by board order, keys busiest first', () => {
	const result = engine.bigramMatrix(BASE, CORPUS);
	assert.equal(result.keyboard, 'iso');
	assert.equal(result.bigrams, TOTAL);
	// r comes before a in the board's order (top row first), so r>c leads a>s.
	assert.deepEqual(result.pairs.map(codes), [
		'KeyF>KeyR',
		'KeyR>KeyC',
		'KeyA>KeyS',
		'KeyF>KeyJ',
		'KeyF>KeyF'
	]);
	assert.deepEqual(
		result.pairs.map((pair) => pair.count),
		[6, 4, 4, 3, 2]
	);
	for (const pair of result.pairs) near(pair.share, (100 * pair.count) / TOTAL, codes(pair));
	// Presses in pairs: f 6+3+2+2 = 13, r 6+4 = 10, a s c 4 each, j 3.
	assert.deepEqual(result.keys, ['KeyF', 'KeyR', 'KeyA', 'KeyS', 'KeyC', 'KeyJ']);
});

check('a corpus without a pair gives an empty matrix', () => {
	const result = engine.bigramMatrix(BASE, { chars: { a: 1 }, bigrams: {} });
	assert.deepEqual(result, { keyboard: 'iso', bigrams: 0, keys: [], pairs: [] });
});

// ======================================
// ======= 3/ Events and points =========
// ======================================

check('events of each pair', () => {
	const pairs = byCodes(engine.bigramMatrix(BASE, CORPUS));
	assert.deepEqual(pairs['KeyF>KeyR'].events, ['sfb']);
	// r to c: index one row above, middle two rows below, toward the pinky.
	assert.deepEqual(pairs['KeyR>KeyC'].events, ['scissors', 'row_jump', 'roll_out']);
	assert.deepEqual(pairs['KeyA>KeyS'].events, ['pinky_ring', 'roll_in']);
	assert.deepEqual(pairs['KeyF>KeyJ'].events, ['hand_change']);
	assert.deepEqual(pairs['KeyF>KeyF'].events, ['repeat']);
});

check('points: weights, grades and the travel of the SFB', () => {
	const result = engine.bigramMatrix(BASE, CORPUS, {
		weights: onlyWeights(engine, {
			sfb: 5,
			sfb_distance: 0.1,
			row_jump: 2,
			scissors: 3,
			roll_in: 1,
			roll_out: 0.5,
			pinky_ring: 0.25
		}),
		grades: {
			sfb: { same_row: 1, one_row: 3, two_rows: 4 },
			row_jump: { adjacent: 0.5, one_apart: 0.5, index_pinky: 0.25, one_row: 0.5, two_rows: 0.75 }
		}
	});
	const pairs = byCodes(result);
	const share = (name) => pairs[name].share;
	// A cost is negative, a gain positive; the SFB spans one row (factor 3).
	near(pairs['KeyF>KeyR'].points, -(5 * 3 + 0.1 * F_TO_R_MM) * share('KeyF>KeyR'), 'sfb');
	// The row jump spans two rows between adjacent fingers: 0.5 x 0.75.
	near(pairs['KeyR>KeyC'].points, (-3 - 2 * 0.5 * 0.75 + 0.5) * share('KeyR>KeyC'), 'scissor');
	near(pairs['KeyA>KeyS'].points, (-0.25 + 1) * share('KeyA>KeyS'), 'roll');
	// A repeat and a hand change are counted but not scored.
	near(pairs['KeyF>KeyJ'].points, 0, 'hand change');
	near(pairs['KeyF>KeyF'].points, 0, 'repeat');
});

check('default weights and grades apply without options', () => {
	const pairs = byCodes(engine.bigramMatrix(BASE, CORPUS));
	const weights = engine.defaultWeights();
	const expected =
		(-weights.scissors - weights.row_jump + weights.roll_out) * pairs['KeyR>KeyC'].share;
	near(pairs['KeyR>KeyC'].points, expected, 'r>c under the defaults');
});

check('points: a counter that is shown but not scored takes no weight', () => {
	const pairs = byCodes(
		engine.bigramMatrix(BASE, CORPUS, {
			weights: onlyWeights(engine, { repeat: 5, hand_change: 7 })
		})
	);
	near(pairs['KeyF>KeyF'].points, 0, 'repeat');
	near(pairs['KeyF>KeyJ'].points, 0, 'hand change');
});

check('counts add up over the character bigrams of one key pair', () => {
	// Fractional counts, both typed on the same two keys.
	const result = engine.bigramMatrix(
		{ id: 'caps', rows: { KeyF: ['f', 'F', null, null], KeyR: ['r', null, null, null] } },
		tables({ fr: 1.5, Fr: 2 })
	);
	assert.equal(result.bigrams, 3.5);
	assert.deepEqual(
		result.pairs.map((pair) => [codes(pair), pair.count, pair.share]),
		[['KeyF>KeyR', 3.5, 100]]
	);
});

check('a letter on an ErgoDox thumb key makes a thumb SFB with the space', () => {
	const layout = layoutOf({ KeyF: 'f', NonConvert: 'e', Space: ' ' });
	const result = engine.bigramMatrix(layout, tables({ 'e ': 3, 'f ': 2 }), { keyboard: 'ergodox' });
	assert.deepEqual(result.pairs.map(codes), ['NonConvert>Space']);
	assert.equal(result.bigrams, 3);
	assert.deepEqual(result.pairs[0].events, ['sfb']);
});

// ======================================
// ======= 4/ Options ===================
// ======================================

check('the keyboard and the fingering profile change the measure', () => {
	assert.equal(engine.bigramMatrix(BASE, CORPUS, { keyboard: 'ansi' }).keyboard, 'ansi');
	const moved = byCodes(
		engine.bigramMatrix(BASE, CORPUS, { profile: { fingers: { KeyR: 'lm' } } })
	);
	// With r on the middle finger, f then r is a row jump toward the pinky side.
	assert.deepEqual(moved['KeyF>KeyR'].events, ['row_jump', 'roll_out']);
});

check('the typing mode chooses between two keys of one character', () => {
	const twice = layoutOf({ KeyR: 'r', KeyF: 'x', KeyJ: 'x' });
	const corpus = tables({ rx: 1 });
	assert.deepEqual(engine.bigramMatrix(twice, corpus).pairs.map(codes), ['KeyR>KeyJ']);
	assert.deepEqual(engine.bigramMatrix(twice, corpus, { typing: 'fixed' }).pairs.map(codes), [
		'KeyR>KeyF'
	]);
});
