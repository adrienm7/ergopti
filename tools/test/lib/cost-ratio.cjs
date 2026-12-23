// tools/test/lib/cost-ratio.cjs

/**
 * ==============================================================================
 * MODULE: Cost Ratio
 * DESCRIPTION:
 * How many times dearer one piece of work is than another, on this machine and at
 * this moment. A number of milliseconds follows the host and its load; a ratio
 * follows the code. The two run in turn and only the fastest run of each counts:
 * another process can slow a run down, never speed it up.
 * ==============================================================================
 */

'use strict';

/**
 * Compares two pieces of work.
 * @param {() => unknown} work What is judged.
 * @param {() => unknown} reference What it is measured against.
 * @param {number} [rounds] Runs of each.
 * @returns {number} The fastest run of work over the fastest run of reference.
 */
function costRatio(work, reference, rounds = 15) {
	const fastest = [Infinity, Infinity];
	for (let round = 0; round < rounds; round++)
		[reference, work].forEach((subject, index) => {
			const started = process.hrtime.bigint();
			subject();
			fastest[index] = Math.min(fastest[index], Number(process.hrtime.bigint() - started));
		});
	return fastest[1] / fastest[0];
}

module.exports = { costRatio };
