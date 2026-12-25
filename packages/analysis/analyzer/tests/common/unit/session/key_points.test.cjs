// packages/analysis/analyzer/tests/common/unit/session/key_points.test.cjs

/**
 * ==============================================================================
 * MODULE: Points And Values Of Each Key
 * DESCRIPTION:
 * What each key costs the score, and one value of every key as the heatmaps
 * read it ({analyzer}/layout-analysis.md, « API » and « Graded costs »).
 * Each table holds a few pairs whose shares are round numbers, so every key's
 * points are worked out from the weights by hand.
 *
 * WHAT IS CHECKED:
 * 1. keyScoreCost: the weights, their defaults, the grades and the floors.
 * 2. keyValues and keyDiff: the presses, costs and gains of every key, and
 *    what they refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	QWERTY,
	assertNear,
	assertPerKey,
	noWeights
} = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: key_points');
const { engine } = loadAnalysis();

// The travel of a key one row from its finger's home key.
const UNIT_MM = 19.05;

const measure = (ngrams, options) =>
	engine.measure(QWERTY, ngrams, { keyboard: 'ortho', ...options });

// ==============================
// ======= 1/ Points ============
// ==============================

// Only the metrics named weigh: the others are set to 0.
const weighing = (weights) => ({ ...noWeights(engine), ...weights });
// Every grade at 1, so a graded metric costs its plain value.
const FLAT = {
	sfb: { same_row: 1, one_row: 1, two_rows: 1 },
	distance: { pinky: 1, ring: 1, middle: 1, index: 1, thumb: 1 }
};

check('a key costs its part of each weighed metric', () => {
	const result = measure({ chars: { e: 1, d: 3 }, bigrams: { de: 1, dj: 3 } });
	// « de » is a quarter of the pairs, half of it each key's; E's travel is
	// one row for one character of four, and its finger all of the load.
	const costs = engine.keyScoreCost(result, weighing({ sfb: 2, distance: 8 }), undefined, FLAT);
	assertPerKey(costs, { KeyE: 2 * 12.5 + 8 * (UNIT_MM / 4), KeyD: 2 * 12.5 }, 'points');
	assert.deepEqual(
		Object.values(engine.keyScoreCost(result, weighing({}))).filter((points) => points !== 0),
		[]
	);
});

check('a weight left out keeps its default, one set to nothing weighs nothing', () => {
	const result = measure({ chars: { d: 1 }, bigrams: { de: 1, dj: 3 } });
	const defaults = engine.defaultWeights();
	const cost = (weights) => engine.keyScoreCost(result, weights).KeyE;
	// E is not pressed: half of a one-row same-finger pair is its only cost.
	assert.equal(engine.defaultGrades().sfb.one_row, 1);
	assertNear(cost(undefined), defaults.sfb * 12.5, 'no weights');
	assertNear(cost({ sfb: 7 }), 7 * 12.5, 'given');
	assertNear(cost({ lsb: 7 }), defaults.sfb * 12.5, 'another');
	assert.equal(cost({ sfb: undefined }), 0);
});

check('a graded metric costs each key by its own grades', () => {
	const result = measure({ chars: { e: 1, q: 1 }, bigrams: { de: 1, ec: 1, fg: 2 } });
	const grades = {
		sfb: { same_row: 1, one_row: 2, two_rows: 5 },
		distance: { pinky: 3, ring: 1, middle: 2, index: 1, thumb: 1 }
	};
	const sfb = engine.keyScoreCost(result, weighing({ sfb: 1 }), undefined, grades);
	// Each pair 25 % of the pairs, « fg » 50 %, half of it for each key.
	assertPerKey(
		sfb,
		{ KeyD: 2 * 12.5, KeyE: 2 * 12.5 + 5 * 12.5, KeyC: 5 * 12.5, KeyF: 25, KeyG: 25 },
		'sfb'
	);
	const travel = engine.keyScoreCost(result, weighing({ distance: 1 }), undefined, grades);
	assertPerKey(travel, { KeyE: (2 * UNIT_MM) / 2, KeyQ: (3 * UNIT_MM) / 2 }, 'distance');
});

check('a floor takes its share off every key, and off no metric at 0', () => {
	const result = measure({ chars: { e: 1 }, bigrams: { de: 1, dj: 3 } });
	const cost = (floors, weights = { sfb: 1 }) =>
		engine.keyScoreCost(result, weighing(weights), floors, FLAT);
	// 25 % of same-finger pairs: a floor of 10 leaves 15 for both keys.
	assertPerKey(cost({ sfb: 10 }), { KeyD: 7.5, KeyE: 7.5 }, 'under');
	assertPerKey(cost({ sfb: 25 }), {}, 'at the floor');
	assertPerKey(cost({ sfb: 40 }), {}, 'above the value');
	assertPerKey(cost({ lsb: 10 }, { lsb: 1 }), {}, 'a value of 0');
	assertPerKey(cost({ lsb: 10 }), { KeyD: 12.5, KeyE: 12.5 }, 'another floor');
});

// ==================================
// ======= 2/ Values by key =========
// ==================================

check('keyValues reads the presses, a cost or a gain of every key', () => {
	const result = measure({
		chars: { d: 3, e: 1 },
		bigrams: { de: 1, sd: 1, ds: 2 },
		trigrams: { fjd: 1 }
	});
	assertPerKey(engine.keyValues(result, 'presses'), { KeyD: 75, KeyE: 25 }, 'presses');
	assertPerKey(engine.keyValues(result, 'sfb'), { KeyD: 12.5, KeyE: 12.5 }, 'sfb');
	assertPerKey(engine.keyValues(result, 'roll_in'), { KeyS: 12.5, KeyD: 12.5 }, 'roll_in');
	assertPerKey(engine.keyValues(result, 'roll_out'), { KeyS: 25, KeyD: 25 }, 'roll_out');
	assertPerKey(
		engine.keyValues(result, 'alternation'),
		{ KeyF: 100 / 3, KeyJ: 100 / 3, KeyD: 100 / 3 },
		'alternation'
	);
	assert.throws(() => engine.keyValues(result, 'home_row'), {
		message: 'layout_analysis: home_row is not a per-key value'
	});
});

check('keyDiff subtracts the second layout key by key, on one keyboard', () => {
	const first = measure({ chars: { d: 3, e: 1 }, bigrams: {} });
	const second = measure({ chars: { d: 1, s: 1 }, bigrams: {} });
	assertPerKey(
		engine.keyDiff(first, second, 'presses'),
		{ KeyD: 25, KeyE: 25, KeyS: -50 },
		'difference'
	);
	const iso = measure({ chars: { d: 1 }, bigrams: {} }, { keyboard: 'iso' });
	assert.throws(() => engine.keyDiff(first, iso, 'presses'), {
		message: 'layout_analysis: keyDiff needs one keyboard (ortho, iso)'
	});
	assert.throws(() => engine.keyDiff(first, second, 'nope'), {
		message: 'layout_analysis: nope is not a per-key value'
	});
});
