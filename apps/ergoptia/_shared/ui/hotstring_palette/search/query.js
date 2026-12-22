// _shared/ui/hotstring_palette/search/query.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search — Query
 * DESCRIPTION:
 * Reads a query: its words and its « #category » filters, and the categories
 * those filters keep.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_SEARCH_PARTS */
(function (parts) {
	'use strict';

	var fold = parts.fold;

	var BLANKS = /\s+/;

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

	Object.assign(parts, { parse, inCategories });
})(HOTSTRING_PALETTE_SEARCH_PARTS);
