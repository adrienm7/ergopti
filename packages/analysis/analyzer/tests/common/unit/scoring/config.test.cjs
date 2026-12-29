// packages/analysis/analyzer/tests/common/unit/scoring/config.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Score Settings File Test
 * DESCRIPTION:
 * scoreConfig() and readScoreConfig() (layout-analysis.md, « API »): the file
 * the Comparer exports, and that an import takes it whole or not at all, each
 * refusal with its code and values.
 *
 * WHAT IS CHECKED:
 * 1. The exported file and the settings read back from it.
 * 2. The format, version, analyser and entries.
 * 3. Weights, floors, graded costs and the other settings.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { refusesAnalysis } = require('../lib/analysis_scoring_refusals.cjs');

const check = createChecks('scoring: config');
const { engine: E, data } = loadAnalysis();

// ===========================
// ======= 1/ Helpers ========
// ===========================

const VERSION = 3;

/** The settings in use, at their defaults. */
const settings = () => ({
	weights: E.defaultWeights(),
	floors: E.defaultFloors(),
	grades: E.defaultGrades(),
	idealLoad: E.defaultIdealLoad(),
	shortcuts: E.defaultShortcuts(),
	formWeights: E.defaultFormFactorWeights()
});

// The format and the analyser are read off an export: both carry the product's
// name. The format is the analyser's name and « -score-settings ».
const { format: FORMAT, analyser: ANALYSER } = E.scoreConfig(settings());

/** A fresh exported file; `edit` changes it. */
const file = (edit = () => {}) => {
	const out = E.scoreConfig(settings());
	edit(out);
	return out;
};

/** Asserts readScoreConfig refuses a value with a code, values and message. */
const refuses = (value, code, values, what) =>
	refusesAnalysis(E, () => E.readScoreConfig(value), code, values, what);

const NOT_OBJECTS = [null, 3, 'x', []];

// ====================================
// ======= 2/ Export and import =======
// ====================================

check('the format is named after the analyser', () => {
	assert.match(ANALYSER, /^[a-z]+$/);
	assert.equal(FORMAT, `${ANALYSER}-score-settings`);
});

check('the file names its format and holds copies of every setting', () => {
	const given = settings();
	given.floors = { sfb: 2 };
	given.grades = { sfb: { one_row: 3 } };
	const out = E.scoreConfig(given);
	assert.deepStrictEqual(out, {
		format: FORMAT,
		schema_version: VERSION,
		analyser: ANALYSER,
		weights: E.defaultWeights(),
		floors: { ...E.defaultFloors(), sfb: 2 },
		grades: { ...E.defaultGrades(), sfb: { ...data.grades.sfb, one_row: 3 } },
		ideal_load: E.defaultIdealLoad(),
		shortcuts: E.defaultShortcuts(),
		form_weights: E.defaultFormFactorWeights()
	});
	for (const [entry, source] of [
		[out.weights, given.weights],
		[out.ideal_load, given.idealLoad],
		[out.shortcuts.letters, given.shortcuts.letters],
		[out.shortcuts.ease, given.shortcuts.ease],
		[out.form_weights, given.formWeights]
	])
		assert.notEqual(entry, source);
});

check('the file is read back as the settings', () => {
	const value = JSON.parse(JSON.stringify(file((f) => (f.weights.sfb = 0))));
	value.floors.sfb = 1.5;
	const read = E.readScoreConfig(value);
	const expected = settings();
	expected.weights.sfb = 0;
	expected.floors.sfb = 1.5;
	assert.deepStrictEqual(read, expected);
	assert.notEqual(read.idealLoad, value.ideal_load);
});

check('settings the import would refuse are not exported', () => {
	const bad = settings();
	delete bad.weights.sfb;
	assert.throws(() => E.scoreConfig(bad), { code: 'config_missing' });
});

// ====================================
// ======= 3/ The file itself =========
// ====================================

check('a settings file is an object', () => {
	for (const value of [undefined, ...NOT_OBJECTS])
		refuses(value, 'config_not_object', {}, 'a score settings file is a JSON object');
});

check('its format, version and analyser are read first', () => {
	refuses(
		{},
		'config_format',
		{ expected: FORMAT, found: 'undefined' },
		`score settings format undefined is not ${FORMAT}`
	);
	refuses(
		{ format: FORMAT, schema_version: 2 },
		'config_version',
		{ found: '2', expected: '3' },
		'score settings schema_version 2 is not 3'
	);
	refuses(
		{ format: FORMAT, schema_version: VERSION, analyser: 'kla' },
		'config_analyser',
		{ found: 'kla', expected: ANALYSER },
		`score settings ${'analyser'} kla is not ${ANALYSER}`
	);
});

check('every entry is there and no other', () => {
	refuses(
		file((f) => (f.extra = 1)),
		'config_unknown_key',
		{ key: 'extra' },
		'unknown score settings entry extra'
	);
	const entries = ['weights', 'floors', 'grades', 'ideal_load', 'shortcuts', 'form_weights'];
	for (const key of entries)
		refuses(
			file((f) => delete f[key]),
			'config_missing',
			{ key },
			`the score settings lack ${key}`
		);
});

// ====================================
// ======= 4/ Weights and floors ======
// ====================================

for (const part of ['weights', 'floors']) {
	check(`${part} is an object`, () => {
		for (const value of NOT_OBJECTS)
			refuses(
				file((f) => (f[part] = value)),
				'config_weight_type',
				{ key: part },
				`${part} is not an object`
			);
	});

	check(`${part}: every metric, no other, each a number at 0 or more`, () => {
		refuses(
			file((f) => (f[part].nothing = 1)),
			'config_unknown_key',
			{ key: `${part}.nothing` },
			`unknown entry ${part}.nothing`
		);
		const key = `${part}.sfb`;
		refuses(
			file((f) => delete f[part].sfb),
			'config_missing',
			{ key },
			`the score settings lack ${key}`
		);
		refuses(
			file((f) => (f[part].sfb = '1')),
			'config_weight_type',
			{ key },
			`${key} is not a number`
		);
		for (const value of [-1, Infinity, NaN])
			refuses(
				file((f) => (f[part].sfb = value)),
				'config_weight_range',
				{ key, value },
				`${key} must be a finite number >= 0`
			);
		const zero = file((f) => (f[part].sfb = 0));
		assert.equal(E.readScoreConfig(zero)[part].sfb, 0);
	});
}

// ====================================
// ======= 5/ Graded costs ============
// ====================================

check('grades is an object of the graded tables', () => {
	for (const value of NOT_OBJECTS)
		refuses(
			file((f) => (f.grades = value)),
			'config_weight_type',
			{ key: 'grades' },
			'grades is not an object'
		);
	refuses(
		file((f) => (f.grades.sfs = {})),
		'config_unknown_key',
		{ key: 'grades.sfs' },
		'unknown graded metric sfs'
	);
	refuses(
		file((f) => delete f.grades.sfb),
		'config_missing',
		{ key: 'grades.sfb' },
		'the score settings lack grades.sfb'
	);
	for (const value of NOT_OBJECTS)
		refuses(
			file((f) => (f.grades.sfb = value)),
			'config_weight_type',
			{ key: 'grades.sfb' },
			'grades.sfb is not an object'
		);
});

check('each table has every grade and no other', () => {
	refuses(
		file((f) => (f.grades.sfb.three_rows = 1)),
		'config_unknown_key',
		{ key: 'grades.sfb.three_rows' },
		'unknown grade grades.sfb.three_rows'
	);
	refuses(
		file((f) => delete f.grades.sfb.one_row),
		'config_missing',
		{ key: 'grades.sfb.one_row' },
		'the score settings lack grades.sfb.one_row'
	);
});

check('each grade is of its table’s type and range', () => {
	const typed = (metric, grade, value, expected) => {
		const key = `grades.${metric}.${grade}`;
		refuses(
			file((f) => (f.grades[metric][grade] = value)),
			'config_weight_type',
			{ key },
			`${key} is not a ${expected}`
		);
	};
	typed('sfb', 'same_row', '1', 'number');
	typed('sfb', 'same_row', true, 'number');
	typed('alternation', 'rewarded', 1, 'boolean');
	const ranged = (metric, grade, value, why) => {
		const key = `grades.${metric}.${grade}`;
		refuses(
			file((f) => (f.grades[metric][grade] = value)),
			'config_weight_range',
			{ key, value },
			`${key} must be ${why}`
		);
	};
	ranged('sfb', 'same_row', -1, 'a finite number >= 0');
	ranged('hand_run', 'length_1', 0, 'a finite number >= 1');
	const off = file((f) => (f.grades.alternation.rewarded = false));
	assert.equal(E.readScoreConfig(off).grades.alternation.rewarded, false);
});

// ====================================
// ======= 6/ The other settings ======
// ====================================

check('the ideal load, shortcuts and form weights are objects the engine accepts', () => {
	for (const key of ['ideal_load', 'shortcuts', 'form_weights'])
		for (const value of NOT_OBJECTS)
			refuses(
				file((f) => (f[key] = value)),
				'config_weight_type',
				{ key },
				`${key} is not an object`
			);
	assert.throws(() => E.readScoreConfig(file((f) => (f.ideal_load.lp += 1))), {
		code: 'ideal_load_sum'
	});
	assert.throws(() => E.readScoreConfig(file((f) => delete f.shortcuts.ease)), {
		code: 'shortcuts_not_object'
	});
	assert.throws(() => E.readScoreConfig(file((f) => (f.form_weights.x = 1))), {
		code: 'form_factor_unknown'
	});
});
