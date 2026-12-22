// packages/analysis/analyzer/src/web/page_turn.js

/**
 * ==============================================================================
 * MODULE: Layout Analysis Page Turns
 * DESCRIPTION:
 * Lets a long computation of the Lab's pages run on the page's thread without
 * freezing it: the work is cut into slices by time, and the page gets a turn
 * (input, paint) between two of them. Scoring the whole layout library takes
 * seconds on a laptop and over ten on a phone.
 *
 * FEATURES & RATIONALE:
 * 1. Slices are bounded by time, not by a count of items: one layout costs a
 *    few milliseconds or fifty, by the corpus and the machine, so a fixed
 *    count is a short task on one and a frozen page on the other.
 * 2. A message, not setTimeout, opens the next slice: browsers hold back a
 *    nested timer by 4 ms, which adds seconds over hundreds of slices.
 * 3. The caller says whether the work is still wanted, before each slice: a
 *    newer request stops the old one at once.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_TURN = (function () {
	'use strict';

	// How long a slice runs before the page gets a turn (ms): one frame, well
	// under the 50 ms a task may take before input feels late. A slice always
	// does one item, so it may run over by the cost of that item.
	const SLICE_MS = 16;

	/**
	 * Gives the page a turn before the next slice.
	 * @returns {Promise<void>} Resolved in a new task.
	 */
	function nextTask() {
		return new Promise((resolve) => {
			const channel = new MessageChannel();
			channel.port1.onmessage = () => {
				channel.port1.close();
				resolve();
			};
			channel.port2.postMessage(null);
		});
	}

	/**
	 * Does the same work for a number of items, in slices.
	 * @param {number} count - How many items there are.
	 * @param {function(number): void} work - Does item i; its error ends the run.
	 * @param {{from?: number, wanted: function(): boolean}} how - The first
	 *   item left to do (0 when absent), and whether the work is still wanted,
	 *   asked after each turn of the page.
	 * @returns {Promise<boolean>} Whether every item was done: false when the
	 *   work was no longer wanted.
	 * @throws {TypeError} Without a count, a work function or wanted().
	 */
	async function inSlices(count, work, how) {
		if (!Number.isInteger(count) || count < 0)
			throw new TypeError(`layout_analysis: ${count} is not a number of items`);
		if (typeof work !== 'function' || !how || typeof how.wanted !== 'function')
			throw new TypeError('layout_analysis: sliced work needs work() and wanted()');
		let at = how.from === undefined ? 0 : how.from;
		while (at < count) {
			const until = performance.now() + SLICE_MS;
			do work(at++);
			while (at < count && performance.now() < until);
			if (at === count) break;
			await nextTask();
			if (!how.wanted()) return false;
		}
		return true;
	}

	return Object.freeze({ SLICE_MS, nextTask, inSlices });
})();
