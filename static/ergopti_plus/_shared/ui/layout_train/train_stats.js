// apps/lab/src/common/layout_train/train_stats.js

/**
 * ==============================================================================
 * MODULE: Layout Train Statistics
 * DESCRIPTION:
 * The live and final measures of Ergopti Lab's typing trainer, from a
 * session's snapshot (train_session.js): speed in words per minute, raw
 * speed, accuracy, errors per key and time.
 *
 * FEATURES & RATIONALE:
 * 1. The usual definitions (Monkeytype, 10FastFingers): a word is five
 *    characters, spaces included. Speed counts the correct characters; raw
 *    speed counts every character typed, wrong ones too.
 * 2. Accuracy is the share of correct characters among the characters
 *    typed; before the first one it is 100 %.
 * 3. Errors per key are sorted by count, then by character, for a stable table.
 * 4. Pure: the page passes the time now; no measure before the first keystroke.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LAYOUT_TRAIN_STATS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// A « word » of typing speed: five characters, the space included.
	const CHARS_PER_WORD = 5;
	const MS_PER_MINUTE = 60000;

	// ============================
	// ======= 2/ Measures ========
	// ============================

	/**
	 * The measures of a session.
	 * @param {object} snapshot - From LAYOUT_TRAIN_SESSION's snapshot().
	 * @param {number} now - The time, in milliseconds (ignored once the exercise is over).
	 * @returns {{elapsedMs: number, wpm: number, raw: number, accuracy: number,
	 *   errors: number, errorsByKey: {char: string, count: number}[]}}
	 */
	function measure(snapshot, now) {
		if (typeof now !== 'number') throw new Error('layout train: the measures need the time');
		const end = snapshot.endedAt !== null ? snapshot.endedAt : now;
		const elapsedMs = snapshot.startedAt === null ? 0 : Math.max(0, end - snapshot.startedAt);
		const minutes = elapsedMs / MS_PER_MINUTE;
		const perMinute = (chars) => (minutes > 0 ? chars / CHARS_PER_WORD / minutes : 0);
		const typed = snapshot.correct + snapshot.errors;
		const errorsByKey = [...snapshot.errorsByChar]
			.map(([char, count]) => ({ char, count }))
			.sort((a, b) => b.count - a.count || (a.char < b.char ? -1 : a.char > b.char ? 1 : 0));
		return {
			elapsedMs,
			wpm: perMinute(snapshot.correct),
			raw: perMinute(snapshot.keystrokes),
			accuracy: typed === 0 ? 100 : (snapshot.correct / typed) * 100,
			errors: snapshot.errors,
			errorsByKey
		};
	}

	return Object.freeze({ CHARS_PER_WORD, measure });
})();
