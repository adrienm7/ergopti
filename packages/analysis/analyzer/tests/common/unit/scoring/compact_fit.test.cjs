// packages/analysis/analyzer/tests/common/unit/scoring/compact_fit.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Compact Fit And Coverage Test
 * DESCRIPTION:
 * compact_fit, char_coverage, coverage_bonus and direct_digits
 * (layout-analysis.md, « Metrics »), on a model shrunk to two form factors, two
 * keyboard formats and a few reference characters, each value worked by hand.
 *
 * WHAT IS CHECKED:
 * 1. The keyboard formats, their hidden keys and the refusal of an unknown one.
 * 2. compact_fit: the weighted mean of the shares typed on each form factor, a
 *    per-format one split over the formats or measured on the chosen one, with
 *    custom weights that never stick to a later analysis.
 * 3. char_coverage, coverage_bonus and direct_digits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: compact_fit');

// Form a lacks KeyA; form p is split over the formats and lacks KeyS, and on
// « small » KeyD too.
const FORMS = {
	a: { weight: 3, missing: ['KeyA'] },
	p: { weight: 2, missing: ['KeyS'], per_keyboard_format: true }
};
const CAP = 4;

const { engine: E, data } = loadAnalysis({
	change(data) {
		data.model.form_factors = structuredClone(FORMS);
		data.model.keyboard_blocks = { numpad: ['KeyD'] };
		data.model.keyboard_formats = [
			{ id: 'full', hides: [] },
			{ id: 'small', hides: ['numpad'] }
		];
		data.model.default_keyboard_format = 'small';
		// Five characters: « q » twice, and « ’ » which is only substituted.
		data.model.reference_characters = 'aqsq’';
		data.model.substitutions = { '’': 'a' };
		data.model.coverage_cap = CAP;
	}
});

// ===========================
// ======= 1/ Helpers ========
// ===========================

/** The corpus: 10 typed occurrences by key, and 10 of « z » no layout here types. */
const CORPUS = E.prepareNgrams({ chars: { a: 1, s: 2, d: 3, f: 4, z: 10 }, bigrams: {} });

const ASDF = {
	KeyA: ['a', null, null, null],
	KeyS: ['s', null, null, null],
	KeyD: ['d', null, null, null],
	KeyF: ['f', null, null, null]
};

/** The metrics of a few rows. */
const metrics = (rows, options, corpus = CORPUS) =>
	E.measure({ id: 't', rows }, corpus, options).metrics;

// Shares of the 20 occurrences: without KeyA 9, without KeyS 8, without KeyS
// and KeyD 5.
const WITHOUT_A = 45;
const WITHOUT_S = 40;
const WITHOUT_S_D = 25;

/** Asserts a float equals a hand-worked value up to rounding. */
const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} is not ${expected}`);

// ====================================
// ======= 2/ Keyboard formats ========
// ====================================

check('each format names the keys its blocks hide', () => {
	assert.deepStrictEqual(E.keyboardFormats(), [
		{ id: 'full', hidden: new Set() },
		{ id: 'small', hidden: new Set(['KeyD']) }
	]);
	assert.equal(E.defaultKeyboardFormat(), 'small');
	assert.deepStrictEqual(E.formatHiddenKeys('small'), new Set(['KeyD']));
	assert.deepStrictEqual(E.formatHiddenKeys('full'), new Set());
});

check('an unknown format is refused', () => {
	assert.throws(() => E.formatHiddenKeys('huge'), { message: 'unknown keyboard format huge' });
	assert.throws(() => metrics(ASDF, { format: 'huge' }), {
		message: 'unknown keyboard format huge'
	});
});

// ===============================
// ======= 3/ Compact fit ========
// ===============================

check('the per-format weight is shared, custom weights do not stick', () => {
	// Weights 3, then 1 and 1 for the two formats of p.
	const all = (3 * WITHOUT_A + WITHOUT_S + WITHOUT_S_D) / 5;
	near(metrics(ASDF).compact_fit, all);
	// a weighs 1, p 3, so 1.5 per format.
	const custom = (WITHOUT_A + 1.5 * WITHOUT_S + 1.5 * WITHOUT_S_D) / 4;
	near(metrics(ASDF, { formWeights: { a: 1, p: 3 } }).compact_fit, custom);
	// Other weights again: a alone.
	near(metrics(ASDF, { formWeights: { a: 1, p: 0 } }).compact_fit, WITHOUT_A);
	near(metrics(ASDF).compact_fit, all);
});

check('a chosen format measures the per-format factor on it alone', () => {
	near(metrics(ASDF, { format: 'small' }).compact_fit, (3 * WITHOUT_A + 2 * WITHOUT_S_D) / 5);
	near(metrics(ASDF, { format: 'full' }).compact_fit, (3 * WITHOUT_A + 2 * WITHOUT_S) / 5);
});

check('a corpus without a character fits nowhere', () => {
	const empty = { chars: {}, bigrams: {} };
	assert.equal(metrics(ASDF, {}, empty).compact_fit, 0);
});

check('form factors that all weigh nothing give no fit', () => {
	const saved = structuredClone(data.model.form_factors);
	for (const form of Object.values(data.model.form_factors)) form.weight = 0;
	// A format of its own: the forms built for the others are kept.
	data.model.keyboard_formats.push({ id: 'none', hides: [] });
	try {
		assert.equal(metrics(ASDF, { format: 'none' }).compact_fit, 0);
	} finally {
		data.model.form_factors = saved;
		data.model.keyboard_formats.pop();
	}
});

// ============================
// ======= 4/ Coverage ========
// ============================

check('char_coverage counts the reference characters typed, substitutes excluded', () => {
	// « a » is typed, « q », « s » and « q » are not, « ’ » only as « a ».
	assert.equal(metrics({ KeyA: ['a', null, null, null] }).char_coverage, 20);
	assert.equal(metrics({ KeyA: ['a', 'q', null, null] }).char_coverage, 60);
	assert.equal(metrics({ KeyA: ['a', 'q', 's', '’'] }).char_coverage, 100);
});

check('coverage_bonus is the distinct characters over the cap, at most 100 %', () => {
	const two = metrics({ KeyA: ['b', 'c', null, null] });
	assert.equal(two.distinct_chars, 2);
	assert.equal(two.coverage_bonus, 50);
	const six = metrics({ KeyA: ['b', 'c', 'g', 'h'], KeyS: ['i', 'j', null, null] });
	assert.equal(six.distinct_chars, 6);
	assert.equal(six.coverage_bonus, 100);
});

check('direct_digits gives ten points per digit on the base layer', () => {
	const rows = {
		Digit1: ['0', '!', null, null],
		Digit2: ['9', null, null, null],
		// The same digit again counts once.
		Digit3: ['9', null, null, null],
		// None of these is a digit on the base layer.
		KeyQ: ['12', null, null, null],
		KeyW: ['/', null, null, null],
		KeyE: [':', null, null, null],
		KeyR: ['', '1', null, null],
		KeyT: [null, '2', '3', null],
		KeyY: [{ dead: 'x' }, null, null, null]
	};
	assert.equal(metrics(rows).direct_digits, 20);
	// A key the keyboard lacks types nothing: ANSI has no key right of left Shift.
	const extra = { IntlBackslash: ['5', null, null, null] };
	assert.equal(metrics({ ...rows, ...extra }).direct_digits, 30);
	assert.equal(metrics({ ...rows, ...extra }, { keyboard: 'ansi' }).direct_digits, 20);
});
