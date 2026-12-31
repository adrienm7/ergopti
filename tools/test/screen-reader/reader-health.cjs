// tools/test/screen-reader/reader-health.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Health
 * DESCRIPTION:
 * Tells a reader that does not work from a page it lost. On one Intel Mac
 * VoiceOver was silent from its start (run 52863378620): the run asked it for
 * 18 targets, three times each, before it said so, and held the machine for
 * forty minutes. A reader that reaches nothing on the first target is started
 * again once; one that then still reaches neither that target nor the next, or
 * that lost more targets than a run allows, ends the run there.
 * ==============================================================================
 */

'use strict';

// The share of targets a reader may fail to reach before the run fails: one
// lost window is the reader's timing, a fifth of them is a broken set-up.
const MAX_UNREACHED_SHARE = 0.2;
// Targets lost in a row from the start that prove the reader, not a page, is at fault.
const DEAD_FROM_START = 2;

/**
 * Follows what a reader reached in one run.
 * @param {string} name - The reader, for the errors.
 * @param {number} total - The targets of the run.
 */
function readerHealth(name, total) {
	const unreached = [];
	let reached = 0;
	let restarted = false;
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
		 * @returns {'restart'|'next'} Start the reader again and take this target again, or go on.
		 * @throws {Error} When the reader is not working.
		 */
		missed(id, reason) {
			if (reached === 0 && !restarted) {
				restarted = true;
				return 'restart';
			}
			unreached.push(id + ': ' + reason);
			if (reached === 0 && unreached.length === DEAD_FROM_START)
				throw new Error(
					`${name} reached nothing, even started again: the reader is not working (${reason})`
				);
			if (unreached.length > most)
				throw new Error(
					`${name} could not reach ${unreached.length} of ${total} targets: the reader is not working`
				);
			return 'next';
		}
	};
}

module.exports = { readerHealth };
