// packages/features/ergotype-engine/src/common/engine/session.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Session
 * DESCRIPTION:
 * One exercise of the typing trainer: the text to type, what the
 * visitor typed so far, and the counts the statistics read (stats.js).
 *
 * FEATURES & RATIONALE:
 * 1. Error modes are a setting. « strict » (the default, maintainer
 *    2026-12-20): a wrong character is not inserted, it counts as an error on
 *    the expected character and the visitor types the right one to go on.
 *    « insert »: a wrong character is inserted, and the exercise ends only
 *    once it is erased with Backspace and the text matches.
 * 2. Timing starts at the first character typed, never at the display, and
 *    stops at the last correct one; times are passed in (milliseconds), so
 *    the module is pure and the tests choose the clock.
 * 3. Errors are counted per expected character, for the per-key table.
 * 4. Fail fast: an empty text, an unknown mode or a character after the end
 *    throws.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TYPING_TRAINER_SESSION = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	const MODES = Object.freeze(['strict', 'insert']);
	const DEFAULT_MODE = MODES[0];

	// ============================
	// ======= 2/ Session =========
	// ============================

	/**
	 * Starts an exercise.
	 * @param {string} text - The text to type.
	 * @param {{mode?: 'strict'|'insert'}} [options]
	 * @returns {object} type, erase, snapshot.
	 */
	function create(text, options) {
		if (typeof text !== 'string' || text === '') throw new Error('typing trainer: nothing to type');
		const mode = (options && options.mode) || DEFAULT_MODE;
		if (!MODES.includes(mode)) throw new Error(`typing trainer: no error mode ${mode}`);
		const target = Array.from(text);
		// What stands typed: the correct prefix, then (insert mode) the wrong characters.
		let done = 0;
		const wrong = [];
		const counts = { correct: 0, errors: 0, keystrokes: 0 };
		const errorsByChar = new Map();
		let startedAt = null;
		let endedAt = null;

		const finished = () => endedAt !== null;

		function start(at) {
			if (typeof at !== 'number') throw new Error('typing trainer: a keystroke needs its time');
			if (startedAt === null) startedAt = at;
		}

		/**
		 * Types one character.
		 * @param {string} char - One character.
		 * @param {number} at - The time, in milliseconds.
		 * @returns {{accepted: boolean, expected: string, finished: boolean}}
		 */
		function type(char, at) {
			if (finished()) throw new Error('typing trainer: the exercise is over');
			if (Array.from(char).length !== 1)
				throw new Error('typing trainer: type one character at a time');
			start(at);
			counts.keystrokes += 1;
			const expected = target[done];
			const right = wrong.length === 0 && char === expected;
			if (right) {
				done += 1;
				counts.correct += 1;
				if (done === target.length) endedAt = at;
			} else {
				counts.errors += 1;
				errorsByChar.set(expected, (errorsByChar.get(expected) || 0) + 1);
				if (mode === 'insert') wrong.push(char);
			}
			return { accepted: right || mode === 'insert', expected, finished: finished() };
		}

		/**
		 * Backspace: erases the last wrong character (insert mode); in strict mode
		 * nothing wrong stands, and the correct text is kept.
		 * @returns {boolean} Whether something was erased.
		 */
		function erase() {
			if (finished() || wrong.length === 0) return false;
			wrong.pop();
			return true;
		}

		/** The state the page draws and the statistics read. */
		function snapshot() {
			return {
				mode,
				text,
				done,
				wrong: wrong.join(''),
				expected: done < target.length ? target[done] : null,
				finished: finished(),
				startedAt,
				endedAt,
				correct: counts.correct,
				errors: counts.errors,
				keystrokes: counts.keystrokes,
				errorsByChar: new Map(errorsByChar)
			};
		}

		return { type, erase, snapshot };
	}

	return Object.freeze({ MODES, DEFAULT_MODE, create });
})();
