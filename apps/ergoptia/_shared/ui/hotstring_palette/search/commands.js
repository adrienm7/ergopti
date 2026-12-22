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

	// How many past searches the up arrow recalls: the last twenty cover a
	// working day of lookups and keep the host's saved list small.
	var HISTORY_LIMIT = 20;
	// The longest pause the field accepts, in minutes: one day. A longer one is
	// a stop, which the pause toggle already is.
	var PAUSE_MAX_MINUTES = 1440;
	var PAUSE_UNITS = { '': 1, m: 1, min: 1, h: 60 };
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

	/**
	 * Reads « pause 15 », « pause 1h » or the localized command word: the
	 * minutes of a timed pause, or null when the query is not that command.
	 * @param {string} query
	 * @param {string[]} words The command words the field accepts, « pause » and
	 *   the active locale's.
	 * @return {number|null}
	 */
	function pauseMinutes(query, words) {
		var parts = fold(query).trim().split(BLANKS);
		if (parts.length !== 2) return null;
		var accepted = (words || []).map(fold);
		if (accepted.indexOf(parts[0]) < 0) return null;
		var match = /^(\d{1,4})(m|min|h)?$/.exec(parts[1]);
		if (!match) return null;
		var minutes = Number(match[1]) * PAUSE_UNITS[match[2] || ''];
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
		var text = String(query || '').trim();
		var kept = (history || []).filter(function (past) {
			return typeof past === 'string' && past !== text && past.trim() !== '';
		});
		if (text !== '') kept.unshift(text);
		return kept.slice(0, HISTORY_LIMIT);
	}

	Object.assign(parts, {
		HISTORY_LIMIT,
		PAUSE_MAX_MINUTES,
		categoryPrefix,
		categorySuggestions,
		acceptCategory,
		pauseMinutes,
		remember
	});
})(HOTSTRING_PALETTE_SEARCH_PARTS);
