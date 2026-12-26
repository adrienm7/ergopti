// tools/lib/text/toml-values.cjs

/**
 * ==============================================================================
 * MODULE: TOML Values
 * DESCRIPTION:
 * Small questions about the values a TOML document decodes to: whether one is
 * a table, and whether two are the same.
 * ==============================================================================
 */

'use strict';

/**
 * True for a TOML table decoded into a plain object.
 * @param {*} value Candidate.
 * @returns {boolean} Whether it is a plain object.
 */
function isPlainObject(value) {
	return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Deep structural equality over TOML values.
 * @param {*} left First value.
 * @param {*} right Second value.
 * @returns {boolean} Equality.
 */
function sameValue(left, right) {
	return JSON.stringify(left) === JSON.stringify(right);
}

module.exports = { isPlainObject, sameValue };
