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
 * 6. Hotstrings: the session keeps the field as a driver sees it, so the
 *    Backspaces and text of a hotstring or of the repeat key (« el★ » gives
 *    « ell ») replace what they erase; a Backspace that follows the previous
 *    input within REPLACE_MS is a driver's and takes back what the erased
 *    characters counted, so a hotstring that yields the text is no error
 *    (maintainer, 2026-12-21).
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
	// A Backspace this soon after the previous character or Backspace is a
	// driver's, not the visitor's: a hotstring or the repeat key erasing what
	// it replaces. The drivers send their Backspaces and text at once (Linux
	// paces a terminal's at 20 ms); a person who sees a typo and erases it
	// takes far longer, and a held Backspace says it repeats.
	const REPLACE_MS = 60;

	// ============================
	// ======= 2/ Equivalences ====
	// ============================

	/**
	 * The settings, defaults filled in.
	 * @param {object} [options] - Some of EQUIVALENCES.
	 * @returns {typeof EQUIVALENCES}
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
	 * @returns The exercise: type, erase, standing, snapshot.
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
		// The field as a driver sees it, one entry per character typed and not
		// erased: right ones, then (insert mode) the wrong ones shown; in strict
		// mode a wrong one is hidden but stays, so a driver's Backspace count
		// (a hotstring's) erases what it typed and not the text before.
		const field = [];
		let done = 0;
		let serial = 0;
		let lastAt = null;
		const counts = { correct: 0, errors: 0, keystrokes: 0 };
		/** @type {Map<string, number>} */
		const errorsByChar = new Map();
		/** @type {number|null} */
		let startedAt = null;
		/** @type {number|null} */
		let endedAt = null;

		const finished = () => endedAt !== null;
		const shownWrong = () => field.filter((entry) => !entry.right && !entry.hidden);

		function stamp(at, what) {
			if (typeof at !== 'number') throw new Error(`typing trainer: ${what} needs its time`);
			if (startedAt === null) startedAt = at;
		}

		function countError(expected, step) {
			counts.errors += step;
			const count = (errorsByChar.get(expected) || 0) + step;
			if (count === 0) errorsByChar.delete(expected);
			else errorsByChar.set(expected, count);
		}

		/**
		 * Types one character.
		 * @param {string} char - One character.
		 * @param {number} at - The time, in milliseconds.
		 * @returns {{accepted: boolean, expected: string, finished: boolean, serial: number}}
		 *   serial names the character for standing().
		 */
		function type(char, at) {
			if (finished()) throw new Error('typing trainer: the exercise is over');
			if (Array.from(char).length !== 1)
				throw new Error('typing trainer: type one character at a time');
			stamp(at, 'a keystroke');
			lastAt = at;
			counts.keystrokes += 1;
			const expected = target[done];
			const right = shownWrong().length === 0 && matches(char, expected);
			serial += 1;
			field.push({ serial, char, right, expected, hidden: !right && mode === 'strict' });
			if (right) {
				done += 1;
				counts.correct += 1;
				if (done === target.length) endedAt = at;
			} else countError(expected, 1);
			return { accepted: right || mode === 'insert', expected, finished: finished(), serial };
		}

		/**
		 * Backspace. One that follows the previous character or Backspace within
		 * REPLACE_MS is a driver's replacement (a hotstring, the repeat key): it
		 * erases the last character typed, right or wrong, and takes back what it
		 * counted, so a hotstring that yields the text is no error. Any other is
		 * the visitor's: it erases the last wrong character typed (shown in insert
		 * mode, hidden in strict mode), its error still counted, and never the
		 * correct text.
		 * @param {number} at - The time, in milliseconds.
		 * @param {{repeat?: boolean}} [how] - repeat: a held key's repetition, always the visitor's.
		 * @returns {boolean} Whether something was erased.
		 */
		function erase(at, how) {
			if (typeof at !== 'number') throw new Error('typing trainer: a Backspace needs its time');
			const replacing =
				!(how && how.repeat) && lastAt !== null && at - lastAt <= REPLACE_MS && at >= lastAt;
			lastAt = at;
			if (finished() || field.length === 0) return false;
			const last = field[field.length - 1];
			if (!replacing) {
				if (last.right) return false;
				field.pop();
				return true;
			}
			field.pop();
			if (last.right) {
				done -= 1;
				counts.correct -= 1;
			} else countError(last.expected, -1);
			counts.keystrokes -= 1;
			return true;
		}

		/**
		 * Whether a wrong character still stands as an error: false once a
		 * driver's replacement took it back. The page waits REPLACE_MS before
		 * it flashes a wrong key, then asks.
		 * @param {number} id - The serial type() returned.
		 * @returns {boolean}
		 */
		function standing(id) {
			const entry = field.find((item) => item.serial === id);
			return Boolean(entry) && !entry.right;
		}

		/** The state the page draws and the statistics read. */
		function snapshot() {
			return {
				mode,
				text,
				done,
				wrong: shownWrong()
					.map((entry) => entry.char)
					.join(''),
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

		return { type, erase, standing, snapshot };
	}

	return Object.freeze({
		MODES,
		DEFAULT_MODE,
		EQUIVALENCES,
		REPLACE_MS,
		equivalences,
		accepted,
		create
	});
})();
