// common/ui/hotstring_trigger_conflicts.js

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts
 * DESCRIPTION:
 * Tells the personal hotstring editor, while a trigger is typed, whether it is
 * free or already taken by another entry, and which entries share its letters:
 * the shorter ones that appear first while it is typed (",d" with « expand at
 * once » in ",date"), and the longer ones that replace it when the typing goes
 * on. The longer one wins on every OS (maintainer decision 2026-12-24), so
 * neither is lost. It also proposes short free triggers built from the
 * replacement, and lists the entries of a library that are really lost, which
 * the editor's « Conflicts » filter shows.
 *
 * FEATURES & RATIONALE:
 * 1. Same firing rules as the three engines: an `auto_expand` entry fires as
 *    soon as the typed text ends with its trigger; any other entry fires when
 *    an end character follows its trigger. A `word` entry needs a word start
 *    before it (the start of the typed trigger, or a character that opens a word,
 *    as is_hotstring_word_char of utils_core.lua says). Only an entry marked
 *    is_case_sensitive_strict keeps its case: is_case_sensitive alone keeps the
 *    case of what is written, and any case fires it.
 * 2. The end characters are injected: the editor passes the generated default
 *    list (common/ui/_generated/terminators.js), the tests their own. Nothing
 *    is guessed here.
 * 3. Pure: no DOM, no host call; the entries are plain objects and come back as
 *    the same objects, so the page can name them and point at them.
 * 4. Code points, not UTF-16 units: « é » or « ★ » is one character, as the
 *    engines count them.
 * 5. The Android and iOS keyboards port this file (Triggers.java, Triggers.swift);
 *    the three replay trigger_advice.cases.json, limits included.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TRIGGER_CONFLICTS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	const WORD_CHAR = /[@\w]|[^\0-\x7F]/u;
	const OPENS_WORD = '“”«\u00a0\u202f‘’‚„‹「『»›';
	const FINAL_SIGMA = /ς/g;
	const COMBINING_MARKS = /\p{M}/gu;
	const LIMITS = Object.freeze({ shortest: 2, longest: 5, most: 5, words: 4 });
	const VERDICT = Object.freeze({ free: 'free', taken: 'taken' });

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
		return caseSensitive ? text : text.toLowerCase().replace(FINAL_SIGMA, 'σ');
	}

	/**
	 * Folds a text one code point at a time, as the engines receive typed text:
	 * lowering a whole word would turn its last « Σ » into « ς ».
	 * @param {string} text - The text to fold.
	 * @param {boolean} caseSensitive - True keeps the case.
	 * @returns {string[]} One folded text per code point.
	 */
	function foldTyped(text, caseSensitive) {
		return chars(text).map((character) => fold(character, caseSensitive));
	}

	/**
	 * Tells whether an entry fires only in the case it is written in.
	 * @param {Object} entry - A hotstring entry.
	 * @returns {boolean} True when the case counts.
	 */
	function keepsCase(entry) {
		return entry.is_case_sensitive_strict === true;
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
		const trigger = foldTyped(entry.trigger, keepsCase(entry));
		const start = typed.length - trigger.length;
		if (start < 0) return false;
		for (let i = 0; i < trigger.length; i++) {
			if (fold(typed[start + i], keepsCase(entry)) !== trigger[i]) return false;
		}
		if (entry.is_word !== true || start === 0) return true;
		const before = typed[start - 1];
		return OPENS_WORD.includes(before) || !WORD_CHAR.test(before);
	}

	/**
	 * Tells whether `other` fires while `target`'s trigger is being typed: its text
	 * appears until `target` completes and takes it back.
	 * @param {Object} other - The entry that might fire first.
	 * @param {Object} target - The entry being typed.
	 * @param {Set<string>} ends - The end characters.
	 * @returns {boolean} True when `other` fires before `target`.
	 */
	function firesWithin(other, target, ends) {
		const folded = (entry) => foldTyped(entry.trigger, keepsCase(other)).join('');
		if (!folded(target).includes(folded(other))) return false;
		const typed = chars(target.trigger);
		// An « at once » target fires on its last character, so only a strict
		// prefix can fire before it; any other target waits for an end character,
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
		const folded = (entry) => foldTyped(entry.trigger, keepsCase(a) && keepsCase(b)).join('');
		return folded(a) === folded(b);
	}

	// ============================
	// ======= 3/ Analysis ========
	// ============================

	/**
	 * Says how a candidate trigger stands against the other entries.
	 * @param {Object} candidate - { trigger, is_word, auto_expand, is_case_sensitive_strict }.
	 * @param {Object[]} others - The other enabled entries (the edited one excluded).
	 * @param {Object} options - { terminators: string[] }.
	 * @returns {{verdict: string, taken: Object[], shorter: Object[], longer: Object[]}}
	 *   `taken`: entries with the same trigger; `shorter`: entries that appear
	 *   first while the candidate is typed; `longer`: entries that replace the
	 *   candidate when the typing goes on.
	 */
	function analyse(candidate, others, options) {
		const ends = terminatorSet(options);
		const result = { verdict: VERDICT.free, taken: [], shorter: [], longer: [] };
		if (!hasTrigger(candidate)) return result;
		(others || []).forEach((other) => {
			if (!hasTrigger(other) || other === candidate) return;
			if (sameTrigger(candidate, other)) result.taken.push(other);
			else if (firesWithin(other, candidate, ends)) result.shorter.push(other);
			else if (firesWithin(candidate, other, ends)) result.longer.push(other);
		});
		if (result.taken.length) result.verdict = VERDICT.taken;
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
			const key = foldTyped(e.trigger, false).join('');
			if (!index.has(key)) index.set(key, []);
			index.get(key).push(i);
		});
		return index;
	}

	/**
	 * Lists the entries of a library that can never fire: the later duplicates of
	 * a trigger. Disabled entries and drafts are expected to be left out by the
	 * caller.
	 * @param {Object[]} entries - Every active entry, in source order.
	 * @returns {Map<Object, {by: Object}>} The lost entries, each with the one that
	 *   fires instead.
	 */
	function losses(entries) {
		const lost = new Map();
		const list = (entries || []).filter(hasTrigger);
		const index = indexByTrigger(list);
		list.forEach((target, ti) => {
			// Of two equal triggers the first one in the file wins, as the
			// loaders keep the first row.
			const winner = index
				.get(foldTyped(target.trigger, false).join(''))
				.find((oi) => oi < ti && sameTrigger(target, list[oi]));
			if (winner !== undefined) lost.set(target, { by: list[winner] });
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
			if (c.length >= LIMITS.shortest && c.length <= LIMITS.longest && out.indexOf(c) === -1)
				out.push(c);
		};
		const initials = words
			.slice(0, LIMITS.words)
			.map((w) => w[0])
			.join('');
		add(initials);
		const first = words[0];
		const consonants = first[0] + first.slice(1).replace(/[aeiouy]/g, '');
		for (let n = LIMITS.shortest; n <= LIMITS.longest; n++) add(consonants.slice(0, n));
		for (let n = LIMITS.shortest; n <= LIMITS.longest; n++) add(first.slice(0, n));
		if (words.length > 1) add(first.slice(0, 2) + words[1].slice(0, 2));
		return out.sort((a, b) => a.length - b.length);
	}

	/**
	 * Proposes short triggers for a replacement, each with its verdict, free
	 * ones first.
	 * @param {string} output - The replacement text.
	 * @param {Object} flags - The flags the new entry will have
	 *   ({ is_word, auto_expand, is_case_sensitive_strict }).
	 * @param {Object[]} others - The other enabled entries.
	 * @param {Object} options - { terminators: string[], suffix?: string } where
	 *   `suffix` (the magic key) is appended to every candidate.
	 * @returns {{trigger: string, verdict: string}[]} At most LIMITS.most.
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
		return free.concat(busy).slice(0, LIMITS.most);
	}

	return Object.freeze({ LIMITS, VERDICT, analyse, losses, suggest });
})();

// Node tests require the module; the page reads the global.
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TRIGGER_CONFLICTS;
