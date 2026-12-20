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
 * 4. Equivalences are settings (Bépoète's text options, maintainer
 *    2026-12-20): ignore case, ignore accents, a plain space for a no-break
 *    space, and ' for ’. accepted() lists what a key may type for an
 *    expected character; the drills ask it too, so a text is typable once
 *    any accepted character is.
 * 5. Fail fast: an empty text, an unknown mode or option, or a character
 *    after the end throws.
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
	// The equivalence settings and their defaults: a no-break space and the
	// typographic apostrophe are typed as the plain ones unless asked otherwise.
	const EQUIVALENCES = Object.freeze({
		ignoreCase: false,
		ignoreAccents: false,
		nbspAsSpace: true,
		apostrophes: true
	});
	const NO_BREAK_SPACES = Object.freeze(['\u00a0', '\u202f']);
	const APOSTROPHES = Object.freeze(["'", '\u2019']);
	const COMBINING_MARKS = /\p{M}/gu;

	// ============================
	// ======= 2/ Equivalences ====
	// ============================

	/**
	 * The settings, defaults filled in.
	 * @param {object} [options] - Some of EQUIVALENCES.
	 * @returns {object}
	 */
	function equivalences(options) {
		const out = { ...EQUIVALENCES };
		for (const [name, value] of Object.entries(options || {})) {
			if (!Object.prototype.hasOwnProperty.call(EQUIVALENCES, name))
				throw new Error(`typing trainer: no equivalence ${name}`);
			if (typeof value !== 'boolean') throw new Error(`typing trainer: ${name} is not a boolean`);
			out[name] = value;
		}
		return out;
	}

	/**
	 * The characters a key may type for an expected character.
	 * @param {string} expected - One character.
	 * @param {object} [options] - Some of EQUIVALENCES.
	 * @returns {string[]} The expected character first.
	 */
	function accepted(expected, options) {
		const settings = equivalences(options);
		const out = new Set([expected]);
		if (settings.nbspAsSpace && NO_BREAK_SPACES.includes(expected)) out.add(' ');
		if (settings.apostrophes && APOSTROPHES.includes(expected))
			for (const mark of APOSTROPHES) out.add(mark);
		if (settings.ignoreAccents) {
			const bare = expected.normalize('NFD').replace(COMBINING_MARKS, '');
			if (Array.from(bare).length === 1) out.add(bare);
		}
		if (settings.ignoreCase)
			for (const char of [...out]) {
				for (const variant of [char.toLowerCase(), char.toUpperCase()])
					if (Array.from(variant).length === 1) out.add(variant);
			}
		return [...out];
	}

	// ============================
	// ======= 3/ Session =========
	// ============================

	/**
	 * Starts an exercise.
	 * @param {string} text - The text to type.
	 * @param {{mode?: 'strict'|'insert', equivalences?: object}} [options] - The error
	 *   mode and some of EQUIVALENCES.
	 * @returns {object} type, erase, snapshot.
	 */
	function create(text, options) {
		if (typeof text !== 'string' || text === '') throw new Error('typing trainer: nothing to type');
		const mode = (options && options.mode) || DEFAULT_MODE;
		if (!MODES.includes(mode)) throw new Error(`typing trainer: no error mode ${mode}`);
		const settings = equivalences(options && options.equivalences);
		const target = Array.from(text);
		const acceptedFor = new Map();
		const matches = (char, expected) => {
			if (!acceptedFor.has(expected)) acceptedFor.set(expected, accepted(expected, settings));
			return acceptedFor.get(expected).includes(char);
		};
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
			const right = wrong.length === 0 && matches(char, expected);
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

	return Object.freeze({ MODES, DEFAULT_MODE, EQUIVALENCES, equivalences, accepted, create });
})();
