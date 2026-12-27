// _shared/ui/hotstring_palette/page/state.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Page State
 * DESCRIPTION:
 * The state of the page and what every part of it uses: the elements, the
 * texts, and the results the query keeps.
 * ==============================================================================
 */

/* global makeHostBridge, HotstringPaletteSearch */
// A classic script's top-level var is a global of the page.
var HOTSTRING_PALETTE_PAGE = {
	// The host's last state, null until it answers « ready ».
	state: null,
	// An action was sent: nothing else is until the host answers.
	busy: false,
	query: '',
	active: 0,
	history: [],
	historyAt: -1,
	// The result whose actions are open, and the focused one of them.
	panel: null,
	panelActive: 0,
	// The labels of the digit keys, on the user's own layout (digits.js).
	digits: [],
	// Whether the field names the active result: only once the arrows or the
	// search moved it from there, so taking the focus it is read as itself.
	fieldPoints: false,
	// The short list of results once the host asked for one (choice_list.js): it
	// owns the keys.
	choiceList: null,
	post: makeHostBridge('hotstring_palette_bridge'),
	el: function (id) {
		return document.getElementById(id);
	}
};

(function (page) {
	'use strict';

	/** The active locale's text of a key, the key itself until the strings land. */
	function t(key) {
		var value = (window._i18n_strings || {})[key];
		return typeof value === 'string' ? value : key;
	}

	/** A text with its {1}, {2} placeholders filled. */
	function fill(key) {
		var args = Array.prototype.slice.call(arguments, 1);
		return t(key).replace(/\{(\d)\}/g, function (whole, at) {
			var value = args[Number(at) - 1];
			return value === undefined ? whole : String(value);
		});
	}

	/** The command words « pause 15 » accepts: the English one and the locale's. */
	function pauseWords() {
		return ['pause', t('hotstring_palette.pause_word')];
	}

	/**
	 * The results the query keeps, in the palette's order. A pause command lists
	 * none: its row hides them, so no key may act on one.
	 */
	function results() {
		if (!page.state) return [];
		if (HotstringPaletteSearch.pauseMinutes(page.query, pauseWords()) !== null) return [];
		return HotstringPaletteSearch.search(page.state.entries, page.query);
	}

	Object.assign(page, { t: t, fill: fill, pauseWords: pauseWords, results: results });
})(HOTSTRING_PALETTE_PAGE);
