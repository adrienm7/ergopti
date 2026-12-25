// packages/analysis/analyzer/tests/common/unit/lib/analysis_scores_layouts.cjs

/**
 * ==============================================================================
 * MODULE: Analyser Score Test Layouts
 * DESCRIPTION:
 * The hand-made layouts and the float assertion that the analyser score tests
 * of the Cyanophage optimiser and of keycraft share.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// Scores are sums of a few ratios: anything beyond rounding is a difference.
const TOLERANCE = 1e-9;

/**
 * A layout with the given base characters.
 * @param {object} chars - Physical key to base cell.
 * @param {object} [more] - Other layout fields.
 * @returns {object} Library layout.
 */
function layoutOf(chars, more = {}) {
	const rows = {};
	for (const [code, cell] of Object.entries(chars)) rows[code] = [cell, null, null, null];
	return { id: 'test', rows, ...more };
}

/**
 * Asserts a number up to floating point rounding.
 * @param {number} actual - Value.
 * @param {number} expected - Value.
 * @param {string} [what] - Label.
 */
function near(actual, expected, what = '') {
	assert.ok(Math.abs(actual - expected) < TOLERANCE, `${what}: ${actual}, expected ${expected}`);
}

module.exports = { layoutOf, near, TOLERANCE };
