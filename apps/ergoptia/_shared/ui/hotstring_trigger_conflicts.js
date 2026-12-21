// _shared/ui/hotstring_trigger_conflicts.js

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts
 * DESCRIPTION:
 * Tells the personal hotstring editor, while a trigger is typed, whether it is
 * free, already taken by another entry, or shadowed: another entry fires while
 * this trigger is still being typed, so this one can never fire (",d" with
 * « expand at once » eats ",date"). It also proposes short free triggers built
 * from the replacement, and lists the entries of a library that are really
 * lost, which the editor's « Conflicts » filter shows.
 *
 * FEATURES & RATIONALE:
 * 1. Same firing rules as the three engines: an `auto_expand` entry fires as
 *    soon as the typed text ends with its trigger; any other entry fires when
 *    an end character follows its trigger. A `word` entry needs a word start
 *    before it (the start of the typed trigger, or a character that is not a
 *    letter or digit). A case-insensitive entry matches any case.
 * 2. The end characters are injected: the editor passes the generated default
 *    list (_shared/ui/_generated/terminators.js), the tests their own. Nothing
 *    is guessed here.
 * 3. Pure: no DOM, no host call; the entries are plain objects and come back as
 *    the same objects, so the page can name them and point at them.
 * 4. Code points, not UTF-16 units: « é » or « ★ » is one character, as the
 *    engines count them.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TRIGGER_CONFLICTS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	const WORD_CHAR = /[\p{L}\p{N}]/u;
	const COMBINING_MARKS = /\p{M}/gu;
	const SUGGESTION_MIN = 2;
	const SUGGESTION_MAX = 5;
	const SUGGESTION_COUNT = 5;
	const INITIALS_WORDS = 4;
	const VERDICT = Object.freeze({ free: 'free', taken: 'taken', shadowed: 'shadowed' });

	// ============================
	// ======= 2/ Helpers =========
	// ============================

	/**
	 * Splits a string into code points.
	 * @param {string} text - Any text.
	 * @returns {string[]} One element per code point.
	 */
	function chars(text) {
		return Array.from(text || '');
	}

	/**
	 * Folds a text for a comparison under an entry's case mode.
	 * @param {string} text - The text to fold.
	 * @param {boolean} caseSensitive - True keeps the case.
	 * @returns {string} The folded text.
	 */
	function fold(text, caseSensitive) {
		return caseSensitive ? text : text.toLowerCase();
	}

	/**
	 * Checks the injected options and returns the end-character set.
	 * @param {Object} options - { terminators: string[] }.
	 * @returns {Set<string>} The end characters.
	 */
	function terminatorSet(options) {
		if (!options || !Array.isArray(options.terminators) || options.terminators.length === 0)
			throw new Error(
				'hotstring_trigger_conflicts: options.terminators must list the end characters'
			);
		return new Set(options.terminators);
	}

	/**
	 * Checks that an entry has a usable trigger.
	 * @param {Object} entry - A hotstring entry.
	 * @returns {boolean} True when the entry has a non-empty string trigger.
	 */
	function hasTrigger(entry) {
		return !!entry && typeof entry.trigger === 'string' && entry.trigger.length > 0;
	}

	/**
	 * Tells whether `entry`'s trigger ends the typed text `typed` (code points)
	 * at a position where it may fire.
	 * @param {Object} entry - The entry that might fire.
	 * @param {string[]} typed - The code points typed so far.
	 * @returns {boolean} True when the trigger ends the text at an admitted start.
	 */
	function endsWithTrigger(entry, typed) {
		const trigger = chars(fold(entry.trigger, entry.is_case_sensitive === true));
		const start = typed.length - trigger.length;
		if (start < 0) return false;
		for (let i = 0; i < trigger.length; i++) {
			if (fold(typed[start + i], entry.is_case_sensitive === true) !== trigger[i]) return false;
		}
		if (entry.is_word !== true || start === 0) return true;
		return !WORD_CHAR.test(typed[start - 1]);
	}

	/**
	 * Tells whether `other` fires while `target`'s trigger is being typed, which
	 * replaces the typed text and loses `target`.
	 * @param {Object} other - The entry that might fire first.
	 * @param {Object} target - The entry being typed.
	 * @param {Set<string>} ends - The end characters.
	 * @returns {boolean} True when `other` fires before `target` can.
	 */
	function firesWithin(other, target, ends) {
		const caseSensitive = other.is_case_sensitive === true;
		if (!fold(target.trigger, caseSensitive).includes(fold(other.trigger, caseSensitive)))
			return false;
		const typed = chars(target.trigger);
		// An « at once » target fires on its last character, so only a strict
		// prefix can cut it short; any other target waits for an end character,
		// so its whole trigger is exposed.
		const lastPosition = target.auto_expand === true ? typed.length - 1 : typed.length;
		for (let k = 1; k <= lastPosition; k++) {
			const prefix = typed.slice(0, k);
			if (other.auto_expand === true) {
				if (endsWithTrigger(other, prefix)) return true;
			} else if (
				k > 1 &&
				ends.has(prefix[k - 1]) &&
				endsWithTrigger(other, prefix.slice(0, k - 1))
			) {
				return true;
			}
		}
		return false;
	}

	/**
	 * Tells whether two entries claim the same trigger.
	 * @param {Object} a - An entry.
	 * @param {Object} b - Another entry.
	 * @returns {boolean} True when either one would fire on the other's trigger.
	 */
	function sameTrigger(a, b) {
		const caseSensitive = a.is_case_sensitive === true && b.is_case_sensitive === true;
		return fold(a.trigger, caseSensitive) === fold(b.trigger, caseSensitive);
	}

	// ============================
	// ======= 3/ Analysis ========
	// ============================

	/**
	 * Says how a candidate trigger stands against the other entries.
	 * @param {Object} candidate - { trigger, is_word, auto_expand, is_case_sensitive }.
	 * @param {Object[]} others - The other enabled entries (the edited one excluded).
	 * @param {Object} options - { terminators: string[] }.
	 * @returns {{verdict: string, taken: Object[], shadowedBy: Object[], shadows: Object[]}}
	 *   `taken`: entries with the same trigger; `shadowedBy`: entries that fire
	 *   first, so the candidate never fires; `shadows`: entries the candidate
	 *   would make unreachable.
	 */
	function analyse(candidate, others, options) {
		const ends = terminatorSet(options);
		const result = { verdict: VERDICT.free, taken: [], shadowedBy: [], shadows: [] };
		if (!hasTrigger(candidate)) return result;
		(others || []).forEach((other) => {
			if (!hasTrigger(other) || other === candidate) return;
			if (sameTrigger(candidate, other)) result.taken.push(other);
			else if (firesWithin(other, candidate, ends)) result.shadowedBy.push(other);
			else if (firesWithin(candidate, other, ends)) result.shadows.push(other);
		});
		if (result.taken.length) result.verdict = VERDICT.taken;
		else if (result.shadowedBy.length) result.verdict = VERDICT.shadowed;
		return result;
	}

	/**
	 * Indexes entries by their lowered trigger, in source order.
	 * @param {Object[]} list - Entries with a trigger.
	 * @returns {Map<string, number[]>} Lowered trigger to indices into `list`.
	 */
	function indexByTrigger(list) {
		const index = new Map();
		list.forEach((e, i) => {
			const key = e.trigger.toLowerCase();
			if (!index.has(key)) index.set(key, []);
			index.get(key).push(i);
		});
		return index;
	}

	/**
	 * Lists the entries of a library that can never fire: a later duplicate of
	 * a trigger, or an entry another one shadows. Disabled entries and drafts are
	 * expected to be left out by the caller. Only the entries whose trigger is a
	 * piece of the target's are tried, so a library of thousands stays fast.
	 * @param {Object[]} entries - Every active entry, in source order.
	 * @param {Object} options - { terminators: string[] }.
	 * @returns {Map<Object, {kind: string, by: Object}>} The lost entries.
	 */
	function losses(entries, options) {
		const ends = terminatorSet(options);
		const lost = new Map();
		const list = (entries || []).filter(hasTrigger);
		const index = indexByTrigger(list);
		list.forEach((target, ti) => {
			const typed = chars(target.trigger.toLowerCase());
			// Of two equal triggers the first one in the file wins, as the
			// loaders keep the first row.
			const twins = index.get(typed.join('')) || [];
			for (const oi of twins) {
				if (oi >= ti) break;
				if (sameTrigger(target, list[oi])) {
					lost.set(target, { kind: VERDICT.taken, by: list[oi] });
					return;
				}
			}
			for (let from = 0; from < typed.length; from++) {
				for (let to = from + 1; to <= typed.length; to++) {
					const pieces = index.get(typed.slice(from, to).join(''));
					if (!pieces) continue;
					for (const oi of pieces) {
						const other = list[oi];
						if (oi === ti || sameTrigger(target, other)) continue;
						if (firesWithin(other, target, ends)) {
							lost.set(target, { kind: VERDICT.shadowed, by: other });
							return;
						}
					}
				}
			}
		});
		return lost;
	}

	// ============================
	// ======= 4/ Suggestions =====
	// ============================

	/**
	 * Lowers a word to unaccented letters and digits.
	 * @param {string} word - A word of the replacement.
	 * @returns {string} The plain spelling.
	 */
	function plain(word) {
		return word
			.normalize('NFD')
			.replace(COMBINING_MARKS, '')
			.toLowerCase()
			.replace(/[^a-z0-9]/g, '');
	}

	/**
	 * Builds the candidate spellings of a replacement, shortest first.
	 * @param {string} output - The replacement text.
	 * @returns {string[]} Unique candidates between the length bounds.
	 */
	function candidatesOf(output) {
		const words = (output || '')
			.split(/[^\p{L}\p{M}\p{N}]+/u)
			.map(plain)
			.filter((w) => w.length > 0);
		if (!words.length) return [];
		const out = [];
		const add = (c) => {
			if (c.length >= SUGGESTION_MIN && c.length <= SUGGESTION_MAX && out.indexOf(c) === -1)
				out.push(c);
		};
		const initials = words
			.slice(0, INITIALS_WORDS)
			.map((w) => w[0])
			.join('');
		add(initials);
		const first = words[0];
		const consonants = first[0] + first.slice(1).replace(/[aeiouy]/g, '');
		for (let n = SUGGESTION_MIN; n <= SUGGESTION_MAX; n++) add(consonants.slice(0, n));
		for (let n = SUGGESTION_MIN; n <= SUGGESTION_MAX; n++) add(first.slice(0, n));
		if (words.length > 1) add(first.slice(0, 2) + words[1].slice(0, 2));
		return out.sort((a, b) => a.length - b.length);
	}

	/**
	 * Proposes short triggers for a replacement, each with its verdict, free
	 * ones first.
	 * @param {string} output - The replacement text.
	 * @param {Object} flags - The flags the new entry will have
	 *   ({ is_word, auto_expand, is_case_sensitive }).
	 * @param {Object[]} others - The other enabled entries.
	 * @param {Object} options - { terminators: string[], suffix?: string } where
	 *   `suffix` (the magic key) is appended to every candidate.
	 * @returns {{trigger: string, verdict: string}[]} At most SUGGESTION_COUNT.
	 */
	function suggest(output, flags, others, options) {
		terminatorSet(options);
		const suffix = (options && options.suffix) || '';
		const rated = candidatesOf(output).map((c) => {
			const candidate = Object.assign({}, flags, { trigger: c + suffix });
			return { trigger: candidate.trigger, verdict: analyse(candidate, others, options).verdict };
		});
		const free = rated.filter((r) => r.verdict === VERDICT.free);
		const busy = rated.filter((r) => r.verdict !== VERDICT.free);
		return free.concat(busy).slice(0, SUGGESTION_COUNT);
	}

	return Object.freeze({ VERDICT, analyse, losses, suggest });
})();

// Node tests require the module; the page reads the global.
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TRIGGER_CONFLICTS;
