// _shared/ui/hotstring_palette/search/match.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search — Matches
 * DESCRIPTION:
 * Reads a query and orders the hotstrings it keeps: by trigger, output,
 * keyword or « #category ». An exact trigger comes first, every other match
 * keeps the host's order, so the rows never jump while one types.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_SEARCH_PARTS */
(function (parts) {
	'use strict';

	var BLANKS = /\s+/;
	var fold = parts.fold;
	var triggerWord = parts.triggerWord;
	var wordOf = parts.wordOf;

	/**
	 * Splits a query into its words and its « #category » filters.
	 * @param {string} query
	 * @return {{terms: string[], categories: string[]}}
	 */
	function parse(query) {
		var terms = [];
		var categories = [];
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
		var word = wordOf(term);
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
		var term = terms[0];
		if (fold(entry.trigger) === term) return true;
		var word = wordOf(term);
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
		var parsed = parse(query);
		var kept = [];
		entries.forEach(function (entry, index) {
			if (!inCategories(entry, parsed.categories)) return;
			if (
				!parsed.terms.every(function (term) {
					return hasTerm(entry, term);
				})
			)
				return;
			var tier;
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

	Object.assign(parts, { parse, search });
})(HOTSTRING_PALETTE_SEARCH_PARTS);
