// packages/analysis/analyzer/tests/common/unit/lib/analysis_scores_oracles.cjs

/**
 * ==============================================================================
 * MODULE: Tools Of The Score Oracles
 * DESCRIPTION:
 * What the hand-written oracles of the analysers' scores share: repeatable
 * random numbers and texts, counts in another unit, and a comparison that
 * forgives the rounding of a floating-point sum.
 *
 * FEATURES & RATIONALE:
 * 1. Repeatable: a seed gives the same text on every machine, so a failure is
 *    replayed as it was.
 * 2. No scoring here: each test keeps its own reading of the definitions.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// Park and Miller's multiplicative congruential generator.
const MULTIPLIER = 48271;
const MODULUS = 2 ** 31 - 1;

/**
 * A repeatable source of whole numbers.
 * @param {number} seed - From 1 to MODULUS - 1.
 * @returns {function(): number} Gives the next number, from 1 to MODULUS - 1.
 */
function randomNumbers(seed) {
	let state = seed;
	return () => {
		state = (state * MULTIPLIER) % MODULUS;
		return state;
	};
}

/**
 * A repeatable text.
 * @param {string} alphabet - The characters it draws from.
 * @param {number} length - How many it draws.
 * @param {number} seed - See randomNumbers().
 * @returns {string} The text.
 */
function randomText(alphabet, length, seed) {
	const next = randomNumbers(seed);
	const chars = Array.from(alphabet);
	return Array.from({ length }, () => chars[next() % chars.length]).join('');
}

/**
 * A count table with every count multiplied.
 * @param {object} table - n-gram → count.
 * @param {number} factor - What each count is multiplied by.
 * @returns {object} The new table.
 */
function multiplied(table, factor) {
	return Object.fromEntries(Object.entries(table).map(([gram, n]) => [gram, n * factor]));
}

/**
 * An equality that forgives the rounding of a floating-point sum.
 * @param {number} tolerance - Relative above 1, absolute below.
 * @returns {function(number, number, string): void} assertClose(got, expected, what).
 */
function closeWithin(tolerance) {
	return (got, expected, what) => {
		const gap = Math.abs(got - expected);
		assert.ok(
			gap <= tolerance * Math.max(1, Math.abs(expected)),
			`${what}: ${got}, expected ${expected}`
		);
	};
}

module.exports = { randomNumbers, randomText, multiplied, closeWithin };
