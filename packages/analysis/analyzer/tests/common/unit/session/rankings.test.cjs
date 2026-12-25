// packages/analysis/analyzer/tests/common/unit/session/rankings.test.cjs

/**
 * ==============================================================================
 * MODULE: Places And Signed Weights
 * DESCRIPTION:
 * Where a layout or a value stands among others, and the sign a weight takes
 * in the points of a pair or a word ({analyzer}/layout-analysis.md,
 * « API »). Each place is counted by hand on short lists of round numbers.
 *
 * WHAT IS CHECKED:
 * 1. standing: wins, ties and losses in each metric's direction, the metrics
 *    without a direction left out, an unknown layout refused.
 * 2. rankAmong and percentiles: the share of the references beaten, a tie
 *    counting half, in each direction; too few references; refusals.
 * 3. Weights in the points of a pair and of a word: gains positive, costs
 *    negative, a metric shown but not scored at 0 whatever weight it is given.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { assertPerKey, noWeights } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: rankings');
const { engine } = loadAnalysis();
const { METRICS, PERCENTILE_MIN_REFERENCES } = engine;

// =============================
// ======= 1/ Standing =========
// =============================

/** A result holding one value on every metric, but the ones given. */
const resultOf = (id, value, given = {}) => ({
	layout: { id },
	metrics: { ...Object.fromEntries(Object.keys(METRICS).map((name) => [name, value])), ...given }
});

check('standing counts who is beaten in the direction of each metric', () => {
	// On sfb (lower is better) b's 2 beats 3 and 5, ties c's 2 and loses to 1.
	const results = [
		resultOf('a', 3),
		resultOf('b', 2),
		resultOf('c', 2),
		resultOf('d', 5),
		resultOf('e', 1)
	];
	const place = engine.standing(results, 'b');
	assert.deepEqual(place.sfb, { beats: 2, ties: 1, loses: 1, others: 4 });
	assert.deepEqual(place.roll_in, { beats: 1, ties: 1, loses: 2, others: 4 });
});

check('standing reads each metric apart, for the scored ones alone', () => {
	const results = [resultOf('a', 1, { sfb: 9, alternation: 7 }), resultOf('b', 1)];
	const place = engine.standing(results, 'a');
	assert.deepEqual(place.sfb, { beats: 0, ties: 0, loses: 1, others: 1 });
	assert.deepEqual(place.alternation, { beats: 1, ties: 0, loses: 0, others: 1 });
	assert.deepEqual(place.sfs, { beats: 0, ties: 1, loses: 0, others: 1 });
	assert.deepEqual(
		Object.keys(place),
		Object.keys(METRICS).filter((id) => ['higher', 'lower'].includes(METRICS[id].better))
	);
	assert.equal('hand_change' in place, false);
});

check('standing refuses a layout that is not among the results', () => {
	assert.throws(() => engine.standing([resultOf('a', 1)], 'z'), {
		message: 'layout_analysis: standing needs the layout z among the results'
	});
});

// ==============================
// ======= 2/ Percentiles =======
// ==============================

// 20 references in no order: 9 and 10 sort as numbers, not as text.
// Frozen: placing a value must not reorder them.
const REFERENCES = Object.freeze([
	10, 9, 1, 2, 3, 100, 4, 5, 6, 7, 8, 11, 12, 12, 12, 12, 13, 14, 15, 16
]);

check('a value beats the references on its better side, a tie counting half', () => {
	const place = Object.fromEntries(
		['lower', 'higher', 'none'].map((better) => [better, engine.rankAmong(better, REFERENCES)])
	);
	// Below 9.5: 1 to 9. Above it: the 11 others of the 20.
	assert.deepEqual(place.higher(9.5), { percent: 45, count: 20 });
	assert.deepEqual(place.lower(9.5), { percent: 55, count: 20 });
	assert.deepEqual(place.none(9.5), { percent: 45, count: 20 });
	// 12: 11 below, 4 ties for 2, 5 above.
	assert.deepEqual(place.higher(12), { percent: 65, count: 20 });
	assert.deepEqual(place.lower(12), { percent: 35, count: 20 });
	// The two ends, outside and on the last reference (half of 1 of 20: 2.5).
	assert.equal(place.higher(0).percent, 0);
	assert.equal(place.lower(0).percent, 100);
	assert.equal(place.higher(101).percent, 100);
	assert.equal(place.lower(101).percent, 0);
	assert.equal(place.higher(1).percent, 3);
	assert.equal(place.higher(100).percent, 98);
	for (const better of ['lower', 'higher', 'none'])
		for (const value of [NaN, Infinity, undefined]) assert.equal(place[better](value), null);
});

check('every reference is placed as counting it by hand would', () => {
	const place = engine.rankAmong('higher', REFERENCES);
	for (const value of REFERENCES) {
		const below = REFERENCES.filter((other) => other < value).length;
		const ties = REFERENCES.filter((other) => other === value).length;
		assert.equal(place(value).percent, Math.round(100 * ((below + ties / 2) / 20)), `${value}`);
	}
});

check('the references are read, not reordered', () => {
	const given = REFERENCES.slice();
	engine.rankAmong('lower', given);
	assert.deepEqual(given, REFERENCES);
});

check('fewer references than the least place nothing', () => {
	assert.equal(PERCENTILE_MIN_REFERENCES, 20);
	assert.equal(engine.rankAmong('lower', REFERENCES.slice(1))(5), null);
	assert.equal(engine.percentiles('sfb', REFERENCES.slice(1))(5), null);
});

check('percentiles reads the direction of its metric', () => {
	assert.equal(engine.percentiles('sfb', REFERENCES)(9.5).percent, 55);
	assert.equal(engine.percentiles('roll_in', REFERENCES)(9.5).percent, 45);
	assert.equal(engine.percentiles('hand_change', REFERENCES)(9.5), null);
});

check('an unknown direction or metric and a reference that is no number are refused', () => {
	assert.throws(() => engine.rankAmong('best', REFERENCES), {
		message: 'layout_analysis: rankAmong of an unknown direction best'
	});
	assert.throws(() => engine.rankAmong('lower', [...REFERENCES, NaN]), {
		message: 'layout_analysis: rankAmong needs numbers'
	});
	assert.throws(() => engine.percentiles('nope', REFERENCES), {
		message: 'layout_analysis: percentiles of an unknown metric nope'
	});
	for (const metric of ['sfb', 'hand_change'])
		assert.throws(() => engine.percentiles(metric, [...REFERENCES, '3']), {
			message: `layout_analysis: percentiles of ${metric} need numbers`
		});
});

// ==================================
// ======= 3/ Signed weights ========
// ==================================

// The left hand's home row: « as » rolls in, « sa » out, « ss » repeats, and
// both rolls are pinky and ring pairs.
const LAYOUT = {
	id: 'home',
	rows: {
		KeyA: ['a', null, null, null],
		KeyS: ['s', null, null, null],
		KeyJ: ['j', null, null, null]
	}
};
const CORPUS = { chars: { a: 1 }, bigrams: { as: 1, sa: 1, ss: 1, sj: 1 } };
const NOTHING = noWeights(engine);

/** Each pair's points: its keys' letters → points. */
function pointsOf(weights) {
	const { pairs } = engine.bigramMatrix(LAYOUT, CORPUS, { weights });
	return Object.fromEntries(
		pairs.map(({ keys, points }) => [
			keys
				.map((code) => code.at(-1))
				.join('')
				.toLowerCase(),
			points
		])
	);
}

/** Asserts the points of exactly these pairs, to rounding. */
function assertPoints(actual, expected) {
	assert.deepEqual(Object.keys(actual).sort(), Object.keys(expected).sort());
	assertPerKey(actual, expected, 'points');
}

check('a gain adds its weight and a cost takes it off', () => {
	// Each pair is a quarter of the pairs.
	assertPoints(pointsOf({ ...NOTHING, roll_in: 2, pinky_ring: 3 }), {
		as: (2 - 3) * 25,
		sa: -3 * 25,
		ss: 0,
		sj: 0
	});
});

check('a metric shown but not scored earns nothing, whatever weight it is given', () => {
	assertPoints(pointsOf({ ...NOTHING, repeat: 5, hand_change: 5, roll_out: 1 }), {
		as: 0,
		sa: 25,
		ss: 0,
		sj: 0
	});
});

check('a weight left out keeps its default, one set to nothing weighs nothing', () => {
	const { roll_in: rollIn, roll_out: rollOut, pinky_ring: pinkyRing } = engine.defaultWeights();
	assertPoints(pointsOf(undefined), {
		as: (rollIn - pinkyRing) * 25,
		sa: (rollOut - pinkyRing) * 25,
		ss: 0,
		sj: 0
	});
	assertPoints(pointsOf({ roll_in: 4, pinky_ring: undefined }), {
		as: 4 * 25,
		sa: rollOut * 25,
		ss: 0,
		sj: 0
	});
});

check('the effort of a word is what its penalties take off', () => {
	const [as] = engine.wordEfforts(
		LAYOUT,
		{ as: 1 },
		{ weights: { ...NOTHING, pinky_ring: 3 } }
	).words;
	assert.equal(as.parts.pinky_ring, 300);
	assert.equal(as.effort, 300);
});
