// tools/mutation/memo.cjs

/**
 * ==============================================================================
 * MODULE: Asked Once
 * DESCRIPTION:
 * Remembers what a function answered, so that a file is read or a test run once
 * however many mutants ask for it.
 * ==============================================================================
 */

'use strict';

/**
 * A function that works out its answer for a key the first time only.
 * @param {(key: K) => V} answer What works it out.
 * @returns {(key: K) => V} The same, remembering every answer.
 * @template K, V
 */
function memo(answer) {
	const known = new Map();
	return (key) => {
		if (!known.has(key)) known.set(key, answer(key));
		return known.get(key);
	};
}

module.exports = { memo };
