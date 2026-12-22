// _shared/ui/hotstring_palette/search.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search
 * DESCRIPTION:
 * The search of the hotstring palette, shared by the three hosts because each
 * one shows the same page (_shared/ui/hotstring_palette). It reads a query the
 * user types and orders the host's hotstrings: by trigger, output, keyword or
 * « #category », ignoring case and accents. It also reads the two commands the
 * field accepts (« #category » pills and « pause 15 ») and keeps the history
 * the up arrow recalls.
 *
 * FEATURES & RATIONALE:
 * 1. Accent-insensitive: « e » finds « é », « oe » finds « œ », so a search
 *    matches what it reads like on every keyboard layout.
 * 2. A trigger is found by its word: « sig » finds « ,sig » and « sig★ », since
 *    the punctuation and the magic key are how a trigger is typed, not how it
 *    is remembered.
 * 3. One order the user can learn: an exact trigger comes first, every other
 *    match keeps the host's order, so the rows never jump while one types.
 *    With an empty query the user's own hotstrings come first.
 * 4. Pure functions over plain data, so the Node tests replay the vectors of
 *    _shared/tests/corpus/hotstring_palette/search_vectors.json in the same vm
 *    context the page runs in (project-shared-ui-logic-is-a-classic-script).
 * ==============================================================================
 */

'use strict';
{
	// How many past searches the up arrow recalls: the last twenty cover a
	// working day of lookups and keep the host's saved list small.
	const HISTORY_LIMIT = 20;
	// The longest pause the field accepts, in minutes: one day. A longer one is
	// a stop, which the pause toggle already is.
	const PAUSE_MAX_MINUTES = 1440;
	const COMBINING_MARKS = /[\u0300-\u036f]/g;
	const LIGATURES = { œ: 'oe', æ: 'ae', ß: 'ss', ø: 'o', ł: 'l', đ: 'd', ı: 'i' };
	// Letters and digits of every script: what remains of a trigger once its
	// punctuation and magic key are dropped.
	const NOT_WORD = /[^\p{L}\p{N}]+/gu;
	const BLANKS = /\s+/;
	const PAUSE_UNITS = { '': 1, m: 1, min: 1, h: 60 };

	/**
	 * Folds case, accents and ligatures, so a search matches what it reads like.
	 * @param {*} text
	 * @return {string}
	 */
	function fold(text) {
		const lower = String(text === null || text === undefined ? '' : text)
			.normalize('NFD')
			.replace(COMBINING_MARKS, '')
			.toLowerCase();
		let out = '';
		for (let index = 0; index < lower.length; index += 1) {
			const char = lower.charAt(index);
			out += Object.prototype.hasOwnProperty.call(LIGATURES, char) ? LIGATURES[char] : char;
		}
		return out;
	}

	/**
	 * The word a trigger is remembered by: its letters and digits, folded.
	 * @param {string} trigger
	 * @return {string}
	 */
	function triggerWord(trigger) {
		return fold(trigger).replace(NOT_WORD, '');
	}

	/**
	 * Splits a query into its words and its « #category » filters.
	 * @param {string} query
	 * @return {{terms: string[], categories: string[]}}
	 */
	function parse(query) {
		const terms = [];
		const categories = [];
		String(query || '')
			.trim()
			.split(BLANKS)
			.forEach(function (token) {
				if (token === '') return;
				if (token.charAt(0) === '#') {
					if (token.length > 1) categories.push(fold(token.slice(1)));
					return;
				}
				terms.push(fold(token));
			});
		return { terms: terms, categories: categories };
	}

	/**
	 * Whether an entry belongs to every category the query names, by its id or
	 * its label, from their start.
	 * @param {object} entry
	 * @param {string[]} categories Folded category filters.
	 * @return {boolean}
	 */
	function inCategories(entry, categories) {
		return categories.every(function (wanted) {
			return (
				fold(entry.category).indexOf(wanted) === 0 ||
				fold(entry.category_label).indexOf(wanted) === 0
			);
		});
	}

	/**
	 * Whether one folded word is found in the entry: its trigger (or the
	 * trigger's word), output, keywords or category label.
	 * @param {object} entry
	 * @param {string} term
	 * @return {boolean}
	 */
	function hasTerm(entry, term) {
		if (fold(entry.trigger).indexOf(term) >= 0) return true;
		const word = term.replace(NOT_WORD, '');
		if (word !== '' && triggerWord(entry.trigger).indexOf(word) >= 0) return true;
		if (fold(entry.output).indexOf(term) >= 0) return true;
		if (fold(entry.category_label).indexOf(term) >= 0) return true;
		return (entry.keywords || []).some(function (keyword) {
			return fold(keyword).indexOf(term) >= 0;
		});
	}

	/**
	 * Whether the query, its words joined, is the entry's trigger itself.
	 * @param {object} entry
	 * @param {string[]} terms
	 * @return {boolean}
	 */
	function isExactTrigger(entry, terms) {
		if (terms.length !== 1) return false;
		const term = terms[0];
		if (fold(entry.trigger) === term) return true;
		const word = term.replace(NOT_WORD, '');
		return word !== '' && triggerWord(entry.trigger) === word;
	}

	/**
	 * The entries a query keeps, in the order the palette lists them: an exact
	 * trigger first, then the host's order. An empty query lists the user's own
	 * hotstrings first.
	 * @param {object[]} entries { id, trigger, output, category, category_label, keywords?, personal? }
	 * @param {string} query
	 * @return {object[]}
	 */
	function search(entries, query) {
		const parsed = parse(query);
		const kept = [];
		entries.forEach(function (entry, index) {
			if (!inCategories(entry, parsed.categories)) return;
			if (
				!parsed.terms.every(function (term) {
					return hasTerm(entry, term);
				})
			)
				return;
			let tier;
			if (parsed.terms.length === 0) tier = entry.personal === true ? 0 : 1;
			else tier = isExactTrigger(entry, parsed.terms) ? 0 : 1;
			kept.push({ entry: entry, tier: tier, index: index });
		});
		kept.sort(function (left, right) {
			return left.tier - right.tier || left.index - right.index;
		});
		return kept.map(function (row) {
			return row.entry;
		});
	}

	/**
	 * The « #category » the field is completing: its last word when it starts
	 * with « # » and nothing follows it.
	 * @param {string} query
	 * @return {string|null} The folded start typed after « # », or null.
	 */
	function categoryPrefix(query) {
		const text = String(query || '');
		if (text === '' || BLANKS.test(text.charAt(text.length - 1))) return null;
		const words = text.split(BLANKS);
		const last = words[words.length - 1];
		return last.charAt(0) === '#' ? fold(last.slice(1)) : null;
	}

	/**
	 * The categories offered as pills while « # » is typed, in the host's order.
	 * @param {object[]} categories { id, label }
	 * @param {string} query
	 * @return {object[]}
	 */
	function categorySuggestions(categories, query) {
		const prefix = categoryPrefix(query);
		if (prefix === null) return [];
		return categories.filter(function (category) {
			return fold(category.id).indexOf(prefix) === 0 || fold(category.label).indexOf(prefix) === 0;
		});
	}

	/**
	 * The query once a pill is accepted: its last word becomes « #id ».
	 * @param {string} query
	 * @param {object} category { id }
	 * @return {string}
	 */
	function acceptCategory(query, category) {
		const text = String(query || '');
		const cut = text.lastIndexOf('#');
		return text.slice(0, cut) + '#' + category.id + ' ';
	}

	/**
	 * Reads « pause 15 », « pause 1h » or the localized command word: the
	 * minutes of a timed pause, or null when the query is not that command.
	 * @param {string} query
	 * @param {string[]} words The command words the field accepts, « pause » and
	 *   the active locale's.
	 * @return {number|null}
	 */
	function pauseMinutes(query, words) {
		const parts = fold(query).trim().split(BLANKS);
		if (parts.length !== 2) return null;
		const accepted = (words || []).map(fold);
		if (accepted.indexOf(parts[0]) < 0) return null;
		const match = /^(\d{1,4})(m|min|h)?$/.exec(parts[1]);
		if (!match) return null;
		const minutes = Number(match[1]) * PAUSE_UNITS[match[2] || ''];
		return minutes >= 1 && minutes <= PAUSE_MAX_MINUTES ? minutes : null;
	}

	/**
	 * The history once a search is kept: most recent first, no duplicate, no
	 * blank, at most HISTORY_LIMIT searches.
	 * @param {string[]} history
	 * @param {string} query
	 * @return {string[]}
	 */
	function remember(history, query) {
		const text = String(query || '').trim();
		const kept = (history || []).filter(function (past) {
			return typeof past === 'string' && past !== text && past.trim() !== '';
		});
		if (text !== '') kept.unshift(text);
		return kept.slice(0, HISTORY_LIMIT);
	}

	// The page reads it as a global, and so does a test's sandbox.
	globalThis.HotstringPaletteSearch = {
		HISTORY_LIMIT: HISTORY_LIMIT,
		PAUSE_MAX_MINUTES: PAUSE_MAX_MINUTES,
		fold: fold,
		triggerWord: triggerWord,
		parse: parse,
		search: search,
		categoryPrefix: categoryPrefix,
		categorySuggestions: categorySuggestions,
		acceptCategory: acceptCategory,
		pauseMinutes: pauseMinutes,
		remember: remember
	};
}
