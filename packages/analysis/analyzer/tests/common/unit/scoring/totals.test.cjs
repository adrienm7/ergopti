// packages/analysis/analyzer/tests/common/unit/scoring/totals.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Score Totals Test
 * DESCRIPTION:
 * The global score (layout-analysis.md, « Global score », « Graded costs »,
 * « Mark ») on results written by hand: a few weights, each total worked by
 * hand, then floors, graded costs, the mark and their refusals.
 *
 * WHAT IS CHECKED:
 * 1. Contributions, weights and floors.
 * 2. Graded metrics: factors per cell, the switch, the run scale.
 * 3. scoreFloors(), scoreGrades(), flatGrades(), gradeMinimum().
 * 4. markIndex() and markPercent().
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { loadAnalysis, createChecks, ENGINE_PATH } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: totals');

const GRADES = {
	sfb: { same_row: 1, one_row: 2, two_rows: 4 },
	row_jump: {
		adjacent: 2,
		one_apart: 3,
		index_pinky: 5,
		one_row: 7,
		two_rows: 11
	},
	distance: { pinky: 2, ring: 3, middle: 5, index: 1, thumb: 1 },
	alternation: { rewarded: false },
	hand_run: {
		length_1: 1,
		length_2: 2,
		length_3: 3,
		length_4: 4,
		length_5: 5,
		length_6: 6,
		growth: 1
	}
};
const WEIGHTS = {
	sfb: 2,
	row_jump: 1,
	distance: 1,
	alternation: 3,
	hand_run: 1,
	roll_in: 10,
	lsb: 4
};
const FLOORS = { sfb: 0, lsb: 0 };

const { engine: E, data } = loadAnalysis({
	change(d) {
		d.weights = { ...WEIGHTS };
		d.floors = { ...FLOORS };
		d.grades = structuredClone(GRADES);
	}
});

// ===========================
// ======= 1/ Helpers ========
// ===========================

const METRICS = {
	sfb: 10,
	row_jump: 100,
	distance: 9,
	alternation: 40,
	hand_run: 25,
	roll_in: 2,
	lsb: 7
};

// Row jump cells: fingers (adjacent, one apart, index and pinky) by rows.
const PARTS = {
	sfb: { same_row: 5, one_row: 3, two_rows: 2 },
	row_jump: {
		adjacent_one_row: 1,
		adjacent_two_rows: 2,
		one_apart_one_row: 3,
		one_apart_two_rows: 4,
		index_pinky_one_row: 5,
		index_pinky_two_rows: 6
	},
	distance: { pinky: 1, ring: 1, middle: 1, index: 4, thumb: 2 }
};

// 1x5 + 2x3 + 4x2.
const SFB_GRADED = 19;
// 14x1 + 22x2 + 21x3 + 33x4 + 35x5 + 55x6.
const ROW_JUMP_GRADED = 758;
// 2x1 + 3x1 + 5x1 + 1x4 + 1x2.
const DISTANCE_GRADED = 16;

/** A result as analyse() shapes it, with what a score reads. */
const result = (metrics = {}, parts = {}) => ({
	metrics: { ...METRICS, ...metrics },
	parts: { ...PARTS, ...parts },
	// QWERTY beside it: nothing but 50 % of lsb, 200 points lost.
	referenceBasis: {
		metrics: {
			sfb: 0,
			row_jump: 0,
			distance: 0,
			alternation: 0,
			hand_run: 0,
			roll_in: 0,
			lsb: 50
		},
		parts: {
			sfb: { same_row: 0, one_row: 0, two_rows: 0 },
			row_jump: Object.fromEntries(Object.keys(PARTS.row_jump).map((k) => [k, 0])),
			distance: { pinky: 0, ring: 0, middle: 0, index: 0, thumb: 0 },
			// No run at all: every keystroke weighs 1.
			hand_run: { start: 0, carry: 0, keystrokes: 3 }
		}
	}
});

// hand_run: a run that always carries on is the whole stream of 3 keystrokes,
// multiplier 3, so 200 % whatever the metric says.
const WHOLE_RUN = { start: 1, carry: 1, keystrokes: 3 };
const RUN_GRADED = 200;

/** Asserts a plain layout_analysis error. */
const refuses = (run, what) => assert.throws(run, { message: `layout_analysis: ${what}` });

// ==================================
// ======= 2/ The score =============
// ==================================

check('each metric adds or takes weight x value, graded ones their grades', () => {
	const score = E.score(result({}, { hand_run: WHOLE_RUN }));
	assert.deepStrictEqual(score.contributions, {
		sfb: -2 * SFB_GRADED,
		row_jump: -ROW_JUMP_GRADED,
		distance: -DISTANCE_GRADED,
		// Not rewarded: 3 x nothing (a product with a negative zero is zero).
		alternation: 0,
		hand_run: -RUN_GRADED,
		roll_in: 20,
		lsb: -28
	});
	const total = -38 - 758 - 16 - 200 + 20 - 28;
	assert.equal(score.total, total);
	assert.equal(score.reference, -200);
	// 100 x (2 - 1020 / 200).
	assert.equal(score.mark, E.markIndex(total, -200));
	assert.ok(Math.abs(score.mark + 310) < 1e-9);
	assert.deepStrictEqual(score.weights, WEIGHTS);
	assert.deepStrictEqual(score.floors, FLOORS);
	assert.deepStrictEqual(score.grades, GRADES);
});

/** The contributions on the plain result, without the run. */
const contributions = (weights, floors, grades, metrics, parts) =>
	E.score(result(metrics, { hand_run: WHOLE_RUN, ...parts }), weights, floors, grades)
		.contributions;

check('the switch on rewards the alternation', () => {
	const grades = { alternation: { rewarded: true } };
	assert.equal(contributions(undefined, undefined, grades).alternation, 120);
});

check('cells that weigh alike give the metric times their factor', () => {
	const grades = { sfb: { same_row: 3, one_row: 3, two_rows: 3 } };
	// The parts need not add up to the metric: the value is read.
	const parts = { sfb: { same_row: 1, one_row: 1, two_rows: 1 } };
	assert.equal(contributions(undefined, undefined, grades, {}, parts).sfb, -60);
	// One other factor and the cells are summed: 3 + 3 + 4.
	grades.sfb.two_rows = 4;
	assert.equal(contributions(undefined, undefined, grades, {}, parts).sfb, -20);
});

check('a given weight replaces its default alone', () => {
	const given = { sfb: 0, roll_in: 1 };
	const score = E.score(result({}, { hand_run: WHOLE_RUN }), given);
	assert.equal(score.contributions.sfb, -0);
	assert.equal(score.contributions.roll_in, 2);
	assert.equal(score.contributions.lsb, -28);
	assert.deepStrictEqual(score.weights, { ...WEIGHTS, ...given });
	assert.deepStrictEqual(E.defaultWeights(), WEIGHTS);
});

check('a penalty counts its part above the floor, a graded one its graded part', () => {
	const above = contributions(undefined, { lsb: 3, sfb: 9 });
	assert.equal(above.lsb, -16);
	assert.equal(above.sfb, -20);
	const under = contributions(undefined, { lsb: 8 });
	assert.equal(under.lsb, -0);
	// A penalty without a default floor takes a given one; a reward has none.
	assert.equal(contributions(undefined, { distance: 6 }).distance, -10);
});

check('a graded metric needs its parts, the switch none', () => {
	const what = "the score of sfb needs analyse()'s parts";
	const without = result({}, { hand_run: WHOLE_RUN });
	delete without.parts.sfb;
	refuses(() => E.score(without), what);
	delete without.parts;
	refuses(() => E.score(without), what);
	const flat = { ...result(), parts: {} };
	flat.referenceBasis.parts = {};
	const zero = Object.fromEntries(Object.keys(WEIGHTS).map((id) => [id, 0]));
	refuses(() => E.score(flat, zero), what);
});

check('a weight is for a scored metric and a finite number at 0 or more', () => {
	const scored = result({}, { hand_run: WHOLE_RUN });
	for (const id of ['nothing', 'repeat'])
		refuses(() => E.score(scored, { [id]: 1 }), `${id} is not a scored metric`);
	for (const value of [-1, NaN, Infinity, 'a'])
		refuses(() => E.score(scored, { lsb: value }), 'weight of lsb must be a finite number >= 0');
});

check('the mark needs the reference measures', () => {
	const message = "the mark needs analyse()'s referenceBasis";
	for (const basis of [undefined, { parts: {} }, { metrics: {} }])
		refuses(() => E.score({ ...result(), referenceBasis: basis }), message);
});

// ===============================
// ======= 3/ Floors =============
// ===============================

check('floors are the defaults with the given ones, as copies', () => {
	assert.deepStrictEqual(E.defaultFloors(), FLOORS);
	assert.deepStrictEqual(E.scoreFloors(), FLOORS);
	assert.deepStrictEqual(E.scoreFloors({ lsb: 2, row_jump: 0.5 }), {
		sfb: 0,
		lsb: 2,
		row_jump: 0.5
	});
	const copy = E.defaultFloors();
	copy.sfb = 9;
	assert.equal(data.floors.sfb, 0);
});

check('a floor needs a weighted penalty metric', () => {
	// repeat: not weighted; roll_in: a reward; sfs: a penalty without a weight here.
	for (const id of ['repeat', 'roll_in', 'sfs', 'nothing'])
		refuses(
			() => E.scoreFloors({ [id]: 1 }),
			`${id} is not a weighted penalty metric, it has no floor`
		);
});

check('a floor is a finite number at 0 or more', () => {
	for (const value of [-1, NaN, Infinity, '1'])
		refuses(() => E.scoreFloors({ lsb: value }), 'floor of lsb must be a finite number >= 0');
});

// ===============================
// ======= 4/ Grades =============
// ===============================

check('grades are the defaults with the given ones, as copies', () => {
	assert.deepStrictEqual(E.defaultGrades(), GRADES);
	assert.deepStrictEqual(E.scoreGrades(null), GRADES);
	const given = E.scoreGrades({ sfb: { one_row: 0 }, hand_run: { growth: 0, length_2: 1 } });
	assert.deepStrictEqual(given.sfb, { same_row: 1, one_row: 0, two_rows: 4 });
	assert.deepStrictEqual(given.hand_run, { ...GRADES.hand_run, growth: 0, length_2: 1 });
	const copy = E.defaultGrades();
	copy.sfb.same_row = 9;
	assert.equal(data.grades.sfb.same_row, 1);
});

check('the flat grades weigh each graded metric by its plain value', () => {
	const ones = (table) => Object.fromEntries(Object.keys(table).map((grade) => [grade, 1]));
	assert.deepStrictEqual(E.flatGrades(), {
		sfb: ones(GRADES.sfb),
		row_jump: ones(GRADES.row_jump),
		distance: ones(GRADES.distance),
		alternation: { rewarded: true },
		// The run scale keeps its defaults.
		hand_run: GRADES.hand_run
	});
});

check('an unknown table or grade and a table that is none are refused', () => {
	refuses(() => E.scoreGrades({ sfs: {} }), 'sfs has no graded costs');
	for (const table of [null, 5, []])
		refuses(() => E.scoreGrades({ sfb: table }), 'the grades of sfb are not an object');
	refuses(() => E.scoreGrades({ sfb: { three_rows: 1 } }), 'sfb has no grade three_rows');
});

check('each grade is of its table’s kind', () => {
	const cases = [
		['sfb', 'same_row', [-1, NaN, Infinity, '2'], 'a finite number >= 0'],
		['alternation', 'rewarded', [1, 'true'], 'a boolean'],
		['hand_run', 'length_1', [0.5], 'a finite number >= 1'],
		['hand_run', 'growth', [-0.5], 'a finite number >= 0']
	];
	for (const [metric, grade, values, why] of cases)
		for (const value of values)
			refuses(
				() => E.scoreGrades({ [metric]: { [grade]: value } }),
				`grade ${grade} of ${metric} must be ${why}`
			);
	refuses(
		() => E.scoreGrades({ sfb: { same_row: undefined } }),
		'grade same_row of sfb must be a finite number >= 0'
	);
});

check('gradeMinimum: 1 for a run multiplier, 0 for a factor or the growth', () => {
	assert.equal(E.gradeMinimum('hand_run', 'length_6'), 1);
	assert.equal(E.gradeMinimum('hand_run', 'growth'), 0);
	assert.equal(E.gradeMinimum('sfb', 'same_row'), 0);
	refuses(() => E.gradeMinimum('alternation', 'rewarded'), 'alternation is a switch, not a number');
});

check('the engine exports itself to a CommonJS loader', () => {
	// Node reads it that way, with no page around it.
	const loaded = { exports: {} };
	new Function('module', fs.readFileSync(ENGINE_PATH, 'utf8'))(loaded);
	assert.equal(loaded.exports.gradeMinimum('hand_run', 'length_2'), 1);
});

// ===============================
// ======= 5/ The mark ===========
// ===============================

check('the mark is an index on QWERTY', () => {
	assert.equal(E.markIndex(-77, -100), 123);
	assert.equal(E.markIndex(-100, -100), 100);
	assert.equal(E.markIndex(0, -100), 200);
	assert.equal(E.markIndex(50, -100), 250);
	assert.equal(E.markIndex(-300, -100), -100);
});

check('a mark needs finite totals', () => {
	const message = 'a mark needs a finite total and a finite QWERTY total';
	for (const value of [NaN, Infinity, -Infinity, undefined]) {
		refuses(() => E.markIndex(value, -1), message);
		refuses(() => E.markIndex(-1, value), message);
	}
});

check('a QWERTY that costs nothing gives no mark', () => {
	for (const reference of [0, 5])
		assert.throws(
			() => E.markIndex(-1, reference),
			(error) => {
				assert.ok(error instanceof E.AnalysisError);
				assert.equal(error.code, 'mark_reference_cost');
				assert.ok(error.values.cost === -reference);
				assert.equal(
					error.message,
					`layout_analysis: QWERTY costs ${-reference} points on these settings; ` +
						'the mark needs it to cost more than 0'
				);
				return true;
			}
		);
});

check('a difference of marks in % of a base mark', () => {
	assert.equal(E.markPercent(3, 150), 2);
	assert.equal(E.markPercent(-3, 150), -2);
	const message = 'a mark percent needs a finite gap and a base mark above 0';
	for (const [gap, base] of [
		[NaN, 1],
		[Infinity, 1],
		[1, 0],
		[1, -1],
		[1, Infinity],
		[1, NaN]
	])
		refuses(() => E.markPercent(gap, base), message);
});
