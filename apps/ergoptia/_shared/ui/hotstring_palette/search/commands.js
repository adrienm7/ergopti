// _shared/ui/hotstring_palette/search/commands.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search — Commands
 * DESCRIPTION:
 * What the field accepts beside words: the « #category » pills, « pause 15 »,
 * and the past searches the up arrow recalls.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_SEARCH_PARTS */
(function (parts) {
	'use strict';

	var BLANKS = /\s+/;
	var fold = parts.fold;

	/**
	 * The « #category » the field is completing: its last word when it starts
	 * with « # » and nothing follows it.
	 * @param {string} query
	 * @return {string|null} The folded start typed after « # », or null.
	 */
	function categoryPrefix(query) {
		var text = String(query || '');
		if (text === '' || BLANKS.test(text.charAt(text.length - 1))) return null;
		var words = text.split(BLANKS);
		var last = words[words.length - 1];
		return last.charAt(0) === '#' ? fold(last.slice(1)) : null;
	}

	/**
	 * The categories offered as pills while « # » is typed, in the host's order.
	 * @param {object[]} categories { id, label }
	 * @param {string} query
	 * @return {object[]}
	 */
	function categorySuggestions(categories, query) {
		var prefix = categoryPrefix(query);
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
		var text = String(query || '');
		var cut = text.lastIndexOf('#');
		return text.slice(0, cut) + '#' + category.id + ' ';
	}

	Object.assign(parts, { categoryPrefix, categorySuggestions, acceptCategory });
})(HOTSTRING_PALETTE_SEARCH_PARTS);
