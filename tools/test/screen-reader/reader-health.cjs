// tools/test/screen-reader/reader-health.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Health
 * DESCRIPTION:
 * Tells a reader that stopped working from a page it lost, once it proved that it
 * reads (reader-proof.cjs): a run ends at the second target in a row lost from the
 * start, or when it lost more targets than a reader's timing explains.
 * ==============================================================================
 */

'use strict';

// The share of targets a reader may fail to reach before the run fails: one
// lost window is the reader's timing, a fifth of them is a broken set-up.
const MAX_UNREACHED_SHARE = 0.2;
// Targets lost in a row from the start that prove the reader, not a page, is at fault.
const DEAD_FROM_START = 2;

/**
 * Follows what a proven reader reached in one run.
 * @param {string} name - The reader, for the errors.
 * @param {number} total - The targets of the run.
 */
function readerHealth(name, total) {
	const unreached = [];
	let reached = 0;
	const most = Math.floor(total * MAX_UNREACHED_SHARE);
	return {
		unreached,
		/** A target was walked. */
		reached() {
			reached++;
		},
		/**
		 * A target was not reached after all its attempts.
		 * @param {string} id
		 * @param {string} reason
		 * @throws {Error} When the reader is not working.
		 */
		missed(id, reason) {
			unreached.push(id + ': ' + reason);
			if (reached === 0 && unreached.length === DEAD_FROM_START)
				throw new Error(
					`${name} read its proof, then reached no target: the reader stopped working (${reason})`
				);
			if (unreached.length > most)
				throw new Error(
					`${name} could not reach ${unreached.length} of ${total} targets: the reader is not working`
				);
		}
	};
}

module.exports = { readerHealth };
