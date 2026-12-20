// _shared/ui/metrics_wpm.js

/**
 * ==============================================================================
 * MODULE: Metrics Words Per Minute
 * DESCRIPTION:
 * The words-per-minute canon of the metrics engine for the shared web pages:
 * the JavaScript twin of metrics.lua compute_wpm_from_events, which the Lua
 * drivers use. The typing trainer measures its speeds with it, so a speed
 * reads the same in the trainer and in the app's typing statistics.
 *
 * FEATURES & RATIONALE:
 * 1. One definition: a word is DEFAULT_CHARS_PER_WORD characters, and no time
 *    or no character gives 0, as in the Lua rule.
 * 2. Pinned: the test-metrics-wpm-canon.cjs gate and both Lua suites replay
 *    _shared/tests/corpus/keystats/wpm_vectors.json, so the twins cannot drift.
 * 3. Pure: a classic script that defines one global, for the pages and a vm.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var METRICS_WPM = (function () {
	'use strict';

	// A word of typing speed is five characters, the space included (metrics.lua).
	const DEFAULT_CHARS_PER_WORD = 5;
	const MS_PER_MINUTE = 60000;

	/**
	 * Words per minute from a character count and an elapsed time.
	 * @param {number} totalChars - Characters typed in the interval.
	 * @param {number} totalTimeMs - The interval, in milliseconds.
	 * @param {number} [charsPerWord] - Characters per word (DEFAULT_CHARS_PER_WORD).
	 * @returns {number} The speed, 0 without time or characters.
	 */
	function computeWpmFromEvents(totalChars, totalTimeMs, charsPerWord) {
		if (typeof totalTimeMs !== 'number' || totalTimeMs <= 0) return 0;
		if (typeof totalChars !== 'number' || totalChars <= 0) return 0;
		const perWord = charsPerWord === undefined ? DEFAULT_CHARS_PER_WORD : charsPerWord;
		if (typeof perWord !== 'number' || !(perWord > 0))
			throw new Error(`metrics wpm: ${perWord} characters per word`);
		return totalChars / perWord / (totalTimeMs / MS_PER_MINUTE);
	}

	return Object.freeze({ DEFAULT_CHARS_PER_WORD, computeWpmFromEvents });
})();
