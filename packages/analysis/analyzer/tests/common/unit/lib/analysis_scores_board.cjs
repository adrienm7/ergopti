// packages/analysis/analyzer/tests/common/unit/lib/analysis_scores_board.cjs

/**
 * ==============================================================================
 * MODULE: Hand-made Board Of The Analysers' Tests
 * DESCRIPTION:
 * What the tests of the Ergo-L analyser and of Keyboard Layout Optimizer
 * share: the letter keys of QWERTY, a comparison of two floats, and scorers on
 * a model a test changed.
 *
 * FEATURES & RATIONALE:
 * 1. Rows written out here, not read from the layout library, so an expected
 *    value worked by hand depends on nothing else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis } = require('./layout_analysis_modules.cjs');

const TOLERANCE = 1e-9;
const LETTER_ROWS = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];

/**
 * The 26 letter keys of QWERTY, each with its upper case on Shift.
 * @returns {object} KeyboardEvent code → four cells.
 */
function letterRows() {
	const rows = {};
	for (const letter of LETTER_ROWS.join('')) {
		const upper = letter.toUpperCase();
		rows[`Key${upper}`] = [letter, upper, null, null];
	}
	return rows;
}

/**
 * Asserts that two numbers agree, to a relative gap above one.
 * @param {number} actual - The measured value.
 * @param {number} expected - The value worked by hand.
 * @param {string} what - Names the value in a failure.
 */
function near(actual, expected, what) {
	assert.ok(
		Math.abs(actual - expected) <= TOLERANCE * Math.max(1, Math.abs(expected)),
		`${what}: ${actual}, expected ${expected}`
	);
}

/**
 * Scorers on a copy of the data where one analyser's model is changed.
 * @param {string} id - The analyser.
 * @param {function(object): void} change - Edits its model.
 * @returns {object} The scorers.
 */
function scoresWith(id, change) {
	return loadAnalysis({ change: (data) => change(data.analysers[id].model) }).scores;
}

module.exports = { letterRows, near, scoresWith };
