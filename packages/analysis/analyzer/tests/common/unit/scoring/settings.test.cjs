// packages/analysis/analyzer/tests/common/unit/scoring/settings.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Editable Settings Test
 * DESCRIPTION:
 * The settings a user edits beside the weights (layout-analysis.md, « API »):
 * the shortcut table with shortcut_left, the compact form factors' weights and
 * the ideal finger load, each with its refusals.
 *
 * WHAT IS CHECKED:
 * 1. shortcut_left on a table of three letters, worked by hand.
 * 2. shortcuts(), formFactorWeights() and idealLoad(): the copies, the bounds
 *    and every refusal with its code and values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { refusesAnalysis } = require('../lib/analysis_scoring_refusals.cjs');

const check = createChecks('scoring: settings');
const { engine: E, data } = loadAnalysis({
	change(d) {
		d.model.shortcut_letters = { a: 2, b: 3, c: 5 };
		d.model.shortcut_key_ease = { KeyA: 1, KeyS: 0.5, IntlBackslash: 1 };
	}
});

// ===========================
// ======= 1/ Helpers ========
// ===========================

const CORPUS = E.prepareNgrams({ chars: { a: 1 }, bigrams: {} });
const row = (base) => [base, null, null, null];

/** shortcut_left of a few rows. */
const left = (rows, command = {}, options = {}) =>
	E.measure({ id: 't', rows, command }, CORPUS, options).metrics.shortcut_left;

/** Asserts an AnalysisError with its code, values and message. */
const refuses = (run, code, values, what) => refusesAnalysis(E, run, code, values, what);

// ====================================
// ======= 2/ shortcut_left ===========
// ====================================

// Usefulness 10 in total: a 2, b 3, c 5.

check('a letter counts its usefulness times the ease of its key', () => {
	// a on KeyA (2 x 1), b on KeyS (3 x 0.5), c on a key without ease.
	const rows = { KeyA: row('A'), KeyS: row('b'), KeyJ: row('c') };
	assert.equal(left(rows), 35);
});

check('the first key holding a letter gives it its ease', () => {
	assert.equal(left({ KeyA: row('b'), KeyS: row('b') }), 30);
	assert.equal(left({ KeyS: row('b'), KeyA: row('b') }), 15);
});

check('a dead key and an empty cell hold no letter', () => {
	assert.equal(left({ KeyS: row(null), KeyD: row({ dead: 'x' }), KeyA: row('a') }), 20);
});

check('the Command layer wins over the base', () => {
	// The command layer puts c on KeyA, whose base « a » then counts nowhere:
	// « a » is on KeyS (2 x 0.5), c on KeyA (5 x 1).
	assert.equal(left({ KeyA: row('a'), KeyS: row('a') }, { KeyA: 'C' }), 60);
	// A command letter moves the one the base puts elsewhere.
	assert.equal(left({ KeyS: row('a') }, { KeyA: 'a' }), 20);
});

check('a letter on a key the keyboard lacks counts nothing', () => {
	const rows = { IntlBackslash: row('c') };
	assert.equal(left(rows), 50);
	assert.equal(left(rows, {}, { keyboard: 'ansi' }), 0);
});

check('a custom table is read, and the model table again after it', () => {
	const rows = { KeyA: row('a'), KeyS: row('b') };
	const table = {
		letters: { a: 1, b: 1, c: 0 },
		ease: { KeyA: 0.4, KeyS: 0.2, IntlBackslash: 0 }
	};
	assert.equal(left(rows), 35);
	assert.ok(Math.abs(left(rows, {}, { shortcuts: table }) - 30) < 1e-9);
	assert.equal(left(rows), 35);
	const useless = { ...table, letters: { a: 0, b: 0, c: 0 } };
	assert.equal(left(rows, {}, { shortcuts: useless }), 0);
});

// ====================================
// ======= 3/ shortcuts() =============
// ====================================

/** A full table; `edit` changes it. */
const table = (edit = () => {}) => {
	const out = E.defaultShortcuts();
	edit(out);
	return out;
};

check('defaultShortcuts is a copy of the model table', () => {
	const copy = E.defaultShortcuts();
	assert.deepStrictEqual(copy, {
		letters: { a: 2, b: 3, c: 5 },
		ease: { KeyA: 1, KeyS: 0.5, IntlBackslash: 1 }
	});
	copy.letters.a = 9;
	copy.ease.KeyA = 0;
	assert.equal(data.model.shortcut_letters.a, 2);
	assert.equal(data.model.shortcut_key_ease.KeyA, 1);
	assert.deepStrictEqual(E.shortcuts(), E.defaultShortcuts());
});

check('shortcuts gives a checked copy, bounds included', () => {
	const given = table((t) => Object.assign(t.letters, { a: 0, b: 10 }));
	Object.assign(given.ease, { KeyA: 0, KeyS: 1 });
	const out = E.shortcuts(given);
	assert.deepStrictEqual(out, given);
	assert.notEqual(out.letters, given.letters);
	assert.notEqual(out.ease, given.ease);
});

check('another shape is refused', () => {
	// A function that carries a whole table is no table either.
	const called = Object.assign(() => null, E.defaultShortcuts());
	for (const value of [null, 0, 'x', 5, {}, { letters: {} }, { ease: {} }, called])
		refuses(
			() => E.shortcuts(value),
			'shortcuts_not_object',
			{},
			'a shortcut table has letters and ease'
		);
});

check('an unknown letter or key is refused', () => {
	refuses(
		() => E.shortcuts(table((t) => (t.letters.z = 1))),
		'shortcut_letter_unknown',
		{ letter: 'z' },
		'unknown shortcut letter z'
	);
	refuses(
		() => E.shortcuts(table((t) => (t.ease.KeyZ = 1))),
		'shortcut_key_unknown',
		{ key: 'KeyZ' },
		'unknown shortcut key KeyZ'
	);
});

check('a value out of range, not finite or missing is refused', () => {
	for (const value of [-1, 10.5, Infinity, NaN, '1', undefined])
		refuses(
			() => E.shortcuts(table((t) => (t.letters.b = value))),
			'shortcut_letter_value',
			{ letter: 'b', max: 10 },
			'shortcut letter b must be a number from 0 to 10'
		);
	for (const value of [-0.1, 1.1, NaN])
		refuses(
			() => E.shortcuts(table((t) => (t.ease.KeyS = value))),
			'shortcut_key_value',
			{ key: 'KeyS', max: 1 },
			'shortcut key KeyS must be a number from 0 to 1'
		);
});

// ====================================
// ======= 4/ Form factor weights =====
// ====================================

const FORM_IDS = Object.keys(data.model.form_factors);

/** Every form factor at one weight; `edit` changes it. */
const weights = (value, edit = () => {}) => {
	const out = Object.fromEntries(FORM_IDS.map((id) => [id, value]));
	edit(out);
	return out;
};

check('the default form weights are the model’s, and given ones are copied', () => {
	const expected = Object.fromEntries(
		FORM_IDS.map((id) => [id, data.model.form_factors[id].weight])
	);
	assert.deepStrictEqual(E.defaultFormFactorWeights(), expected);
	assert.deepStrictEqual(E.formFactorWeights(), expected);
	const given = weights(0, (w) => (w[FORM_IDS[1]] = 0.5));
	const out = E.formFactorWeights(given);
	assert.deepStrictEqual(out, given);
	assert.notEqual(out, given);
});

check('form weights are an object', () => {
	for (const value of [null, 0, 3, 'x'])
		refuses(
			() => E.formFactorWeights(value),
			'form_weights_not_object',
			{},
			'form factor weights are an object'
		);
});

check('every form factor, no other, each at 0 or more, not all 0', () => {
	refuses(
		() => E.formFactorWeights(weights(1, (w) => (w.other = 1))),
		'form_factor_unknown',
		{ form: 'other' },
		'unknown form factor other'
	);
	const id = FORM_IDS[0];
	for (const value of [-1, NaN, Infinity, '1', undefined])
		refuses(
			() => E.formFactorWeights(weights(1, (w) => (w[id] = value))),
			'form_factor_weight',
			{ form: id },
			`form factor ${id} needs a weight >= 0`
		);
	refuses(
		() => E.formFactorWeights(weights(0)),
		'form_weights_zero',
		{},
		'at least one form factor needs a weight'
	);
});

// ====================================
// ======= 5/ Ideal load ==============
// ====================================

const LOAD = { lp: 6, lr: 11, lm: 16, li: 17, ri: 17, rm: 16, rr: 11, rp: 6 };

check('the default ideal load is a copy of the model’s', () => {
	const copy = E.defaultIdealLoad();
	assert.deepStrictEqual(copy, data.model.ideal_finger_load);
	copy.lp = 99;
	assert.notEqual(data.model.ideal_finger_load.lp, 99);
	assert.deepStrictEqual(E.idealLoad(), E.defaultIdealLoad());
});

check('a load is taken within 0.05 of 100, equal neighbours allowed', () => {
	assert.equal(E.idealLoad(LOAD), LOAD);
	for (const rp of [6.04, 5.96]) assert.ok(E.idealLoad({ ...LOAD, rp }));
	const flat = { lp: 12.5, lr: 12.5, lm: 12.5, li: 12.5, ri: 12.5, rm: 12.5, rr: 12.5, rp: 12.5 };
	assert.deepStrictEqual(E.idealLoad(flat), flat);
});

check('exactly the eight fingers are needed', () => {
	const { rp, ...seven } = LOAD;
	for (const load of [seven, { ...LOAD, lt: 0 }, { ...seven, lt: rp }])
		refuses(
			() => E.idealLoad(load),
			'ideal_load_fingers',
			{},
			'idealLoad needs exactly lp, lr, lm, li, ri, rm, rr, rp'
		);
});

check('each share is a finite number at 0 or more', () => {
	for (const value of [-1, NaN, Infinity, '6'])
		refuses(
			() => E.idealLoad({ ...LOAD, lp: value }),
			'ideal_load_share',
			{ finger: 'lp' },
			'idealLoad.lp must be a finite number >= 0'
		);
	// A finger may carry nothing.
	assert.ok(E.idealLoad({ ...LOAD, lp: 0, li: 23 }));
});

check('the shares sum to 100', () => {
	for (const rp of [7, 5])
		refuses(
			() => E.idealLoad({ ...LOAD, rp }),
			'ideal_load_sum',
			{ sum: 94 + rp },
			`idealLoad sums to ${94 + rp}, not 100`
		);
});

check('each hand keeps pinky ≤ ring ≤ middle ≤ index', () => {
	const cases = [
		[{ ...LOAD, lp: 12, lr: 11, li: 11 }, 'lr', 'lp'],
		[{ ...LOAD, rm: 10, ri: 23 }, 'rm', 'rr'],
		[{ ...LOAD, li: 15, ri: 19 }, 'li', 'lm']
	];
	for (const [load, finger, below] of cases)
		refuses(
			() => E.idealLoad(load),
			'ideal_load_order',
			{ finger, below },
			`idealLoad.${finger} is below idealLoad.${below}`
		);
});
