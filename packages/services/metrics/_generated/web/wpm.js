// packages/services/metrics/_generated/web/wpm.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: packages/services/metrics/src/web/metrics_wpm.js
// Run: node tools/build/site/gen-metrics-web-recorder-timings.cjs
// ==========================================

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

export { METRICS_WPM };
