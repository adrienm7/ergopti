// tools/lib/seeded-random.cjs

/**
 * ==============================================================================
 * MODULE: Seeded Random Numbers
 * DESCRIPTION:
 * A repeatable source of numbers (mulberry32), for a build that draws at random
 * and must give the same bytes twice.
 * ==============================================================================
 */

'use strict';

/**
 * A repeatable source of numbers.
 * @param {number} seed The seed.
 * @returns {() => number} Numbers from 0 to 1.
 */
function seeded(seed) {
	let state = seed | 0;
	return () => {
		state = (state + 0x6d2b79f5) | 0;
		let mixed = Math.imul(state ^ (state >>> 15), 1 | state);
		mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed;
		return ((mixed ^ (mixed >>> 14)) >>> 0) / 2 ** 32;
	};
}

module.exports = { seeded };
