// packages/analysis/analyzer/tests/common/unit/lib/analysis_reports_fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Report Fixtures For Tests
 * DESCRIPTION:
 * The tiny layouts, n-gram tables, weights and float comparison the analysis
 * report tests (matrix, words, movements, key windows) share.
 *
 * FEATURES & RATIONALE:
 * 1. A layout is a list of « code: character » pairs, so a test reads as the
 *    keys it types.
 * 2. One owner of the fixtures: a change of the library shape is one edit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// Shares and points are floating sums of the same terms in another order.
const TOLERANCE = 1e-9;

/**
 * Asserts two numbers are equal to the last floating bits.
 * @param {number} actual - The measured value.
 * @param {number} expected - The value worked by hand.
 * @param {string} what - Named in the failure.
 */
function near(actual, expected, what) {
	assert.ok(Math.abs(actual - expected) < TOLERANCE, `${what}: ${actual} != ${expected}`);
}

/**
 * A layout from « code: character » pairs on the base level.
 * @param {Object<string, string>} keys - Code → character.
 * @returns {object} Library shape input.
 */
function layoutOf(keys) {
	const rows = {};
	for (const [code, char] of Object.entries(keys)) rows[code] = [char, null, null, null];
	return { id: 'tiny', rows };
}

/**
 * The count tables of bigrams and trigrams, each of their characters counted
 * once per use.
 * @param {Object<string, number>} [bigrams] - Token → count.
 * @param {Object<string, number>} [trigrams] - Token → count.
 * @returns {{chars: object, bigrams: object, trigrams: object}} Counts.
 */
function tables(bigrams = {}, trigrams = {}) {
	const chars = {};
	for (const table of [bigrams, trigrams])
		for (const [token, n] of Object.entries(table))
			for (const char of token) chars[char] = (chars[char] || 0) + n;
	return { chars, bigrams, trigrams };
}

/**
 * Every score weight at 0 but the given ones, so a result is those terms alone.
 * @param {object} engine - The analysis engine.
 * @param {Object<string, number>} given - Metric → weight.
 * @returns {object} All the weights.
 */
function onlyWeights(engine, given) {
	const weights = {};
	for (const id of Object.keys(engine.defaultWeights())) weights[id] = 0;
	return Object.assign(weights, given);
}

module.exports = { near, layoutOf, tables, onlyWeights };
