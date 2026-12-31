// common/ui/search_status.js

/**
 * ==============================================================================
 * MODULE: Search Status
 * DESCRIPTION:
 * Writes what a search found in the status line of a window whose field filters
 * a list, so that a screen reader says it: once, after the active choice.
 *
 * FEATURES & RATIONALE:
 * 1. A count written as the user types is lost: the reader says the active choice
 *    after each letter and drops the count behind it (Orca 51.1 said it once in five
 *    searches). Written once the typing stops, it said « Copy, Results: 2 » each time.
 * 2. A text no search asked for (a refusal, an empty history, the count as the window
 *    opens) is written at once and takes the place of a count still waiting.
 * ==============================================================================
 */

(function () {
	'use strict';

	// Longer than the time between two letters, and than the reader takes to start
	// saying the active choice.
	var PAUSE_MS = 500;
	// The count waiting for each status line, as the timer that writes it.
	var waiting = new Map();

	/**
	 * Writes a text at once.
	 * @param {Element} line The status line.
	 * @param {string} text
	 */
	function tell(line, text) {
		clearTimeout(waiting.get(line));
		waiting.delete(line);
		// The same text written again is said again.
		if (line.textContent !== text) line.textContent = text;
	}

	/**
	 * Writes what a search found once the typing stops.
	 * @param {Element} line The status line.
	 * @param {string} text
	 */
	function tellFound(line, text) {
		clearTimeout(waiting.get(line));
		waiting.set(
			line,
			setTimeout(function () {
				tell(line, text);
			}, PAUSE_MS)
		);
	}

	/**
	 * Whether a count still waits: what reads the page then reads the one before.
	 * @returns {boolean}
	 */
	function isWaiting() {
		return waiting.size > 0;
	}

	window.SearchStatus = {
		PAUSE_MS: PAUSE_MS,
		tell: tell,
		tellFound: tellFound,
		isWaiting: isWaiting
	};
})();
