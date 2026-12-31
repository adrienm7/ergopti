// packages/features/ergotype-engine/src/common/engine/stats.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Statistics
 * DESCRIPTION:
 * The live and final measures of the typing trainer, from a session's
 * snapshot (session.js): speed in words per minute, raw speed, accuracy,
 * errors per key and time.
 *
 * FEATURES & RATIONALE:
 * 1. Speeds are the metrics engine's words per minute (metrics_wpm.js, the
 *    twin of metrics.lua that the app's typing statistics use), passed in by
 *    the caller: speed counts the correct characters, raw speed every
 *    character typed, wrong ones too. This module writes no formula of its own.
 * 2. Accuracy is the share of correct characters among the characters
 *    typed; before the first one it is 100 %.
 * 3. Errors per key are sorted by count, then by character, for a stable table.
 * 4. Pure: the page passes the time now; no measure before the first keystroke.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TYPING_TRAINER_STATS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Measures ========
	// ============================

	/**
	 * The measures of a session.
	 * @param {object} snapshot - From TYPING_TRAINER_SESSION's snapshot().
	 * @param {number} now - The time, in milliseconds (ignored once the exercise is over).
	 * @param {{computeWpmFromEvents: function(number, number): number}} wpm - The metrics
	 *   engine's words per minute (METRICS_WPM).
	 * @returns {{elapsedMs: number, wpm: number, raw: number, accuracy: number,
	 *   errors: number, errorsByKey: {char: string, count: number}[]}}
	 */
	function measure(snapshot, now, wpm) {
		if (typeof now !== 'number') throw new Error('typing trainer: the measures need the time');
		if (!wpm || typeof wpm.computeWpmFromEvents !== 'function')
			throw new Error('typing trainer: pass the metrics words per minute (METRICS_WPM)');
		const end = snapshot.endedAt !== null ? snapshot.endedAt : now;
		const elapsedMs = snapshot.startedAt === null ? 0 : Math.max(0, end - snapshot.startedAt);
		const typed = snapshot.correct + snapshot.errors;
		const errorsByKey = [...snapshot.errorsByChar]
			.map(([char, count]) => ({ char, count }))
			.sort((a, b) => b.count - a.count || (a.char < b.char ? -1 : a.char > b.char ? 1 : 0));
		return {
			elapsedMs,
			wpm: wpm.computeWpmFromEvents(snapshot.correct, elapsedMs),
			raw: wpm.computeWpmFromEvents(snapshot.keystrokes, elapsedMs),
			accuracy: typed === 0 ? 100 : (snapshot.correct / typed) * 100,
			errors: snapshot.errors,
			errorsByKey
		};
	}

	return Object.freeze({ measure });
})();
