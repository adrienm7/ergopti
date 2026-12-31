// tools/lib/hotstrings/seeded-draws.cjs

/**
 * ==============================================================================
 * MODULE: Seeded Draws
 * DESCRIPTION:
 * The random draws of the drawn cases (tools/codegen/hotstrings/): the same ones on
 * every machine, so a red names the same case everywhere.
 * ==============================================================================
 */

'use strict';

/**
 * A generator of 32-bit draws (mulberry32).
 * @param {number} seed
 * @returns {function(number): number} A draw below its argument.
 */
function drawer(seed) {
	let state = seed >>> 0;
	return (below) => {
		state = (state + 0x6d2b79f5) >>> 0;
		let mixed = Math.imul(state ^ (state >>> 15), state | 1);
		mixed ^= mixed + Math.imul(mixed ^ (mixed >>> 7), mixed | 61);
		return ((mixed ^ (mixed >>> 14)) >>> 0) % below;
	};
}

module.exports = { drawer };
