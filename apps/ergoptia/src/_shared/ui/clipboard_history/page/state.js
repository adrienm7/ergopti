// _shared/ui/clipboard_history/page/state.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Page State
 * DESCRIPTION:
 * The state of the page and what every part of it uses: the elements, the
 * texts, the copies the search keeps and the active one.
 * ==============================================================================
 */

/* global makeHostBridge, ClipboardSearch */
// A classic script's top-level var is a global of the page.
var CLIPBOARD_HISTORY_PAGE = {
	// The host's last state, null until it answers « ready ».
	state: null,
	// The rules of clipboard.json, from the first state: { data, kinds, clean }.
	rules: null,
	// The window was asked to close: nothing else is sent.
	busy: false,
	query: '',
	app: '',
	// The id of the active copy, so a change of the list never moves it to another.
	active: null,
	// The ids chosen to be pasted together, in the order they were.
	chosen: [],
	// The join between them, one of the rules' own.
	join: null,
	// The sensitive copies the user asked to see, by id.
	shown: new Set(),
	// The pictures the host gave, by id; an empty text is one that did not open.
	pictures: new Map(),
	// How many copies are drawn; more once the user goes further down.
	drawn: 0,
	// Whether the field names the active copy: only once the arrows or the search
	// moved it from there, so taking the focus it is read as itself.
	fieldPoints: false,
	post: makeHostBridge('clipboard_history_bridge'),
	el: function (id) {
		return document.getElementById(id);
	}
};

(function (page) {
	'use strict';

	// The copies drawn at first, and added each time.
	var DRAWN_STEP = 100;
	page.drawn = DRAWN_STEP;

	/** The active locale's text of a key, the key itself until the strings land. */
	function t(key) {
		var value = (window._i18n_strings || {})[key];
		return typeof value === 'string' ? value : key;
	}

	/** A text with its {1}, {2} placeholders filled. */
	function fill(key) {
		// The key is the first argument, so {1} is the second.
		var given = arguments;
		return t(key).replace(/\{([1-9])\}/g, function (whole, at) {
			return given[at] === undefined ? whole : given[at];
		});
	}

	/** The copies the search keeps, in the order they are shown. */
	function copies() {
		if (!page.state) return [];
		return ClipboardSearch.search(
			page.state.clips,
			{ words: page.query, app: page.app },
			page.indexOf
		);
	}

	/** The active copy among those shown; the first one when it is gone. */
	function activeOf(list) {
		var found = list.filter(function (clip) {
			return clip.id === page.active;
		})[0];
		return found || list[0] || null;
	}

	/** Sends one action of this session; one that closes the window is the last. */
	function send(action, fields, closes) {
		if (!page.state || page.busy) return;
		page.busy = closes === true;
		page.post(Object.assign({ action: action, session: page.state.session }, fields));
	}

	/** Closes the window. */
	function cancel() {
		if (page.busy) return;
		page.busy = true;
		page.post({ action: 'cancel', session: page.state ? page.state.session : '' });
	}

	Object.assign(page, {
		DRAWN_STEP: DRAWN_STEP,
		t: t,
		fill: fill,
		copies: copies,
		activeOf: activeOf,
		send: send,
		cancel: cancel
	});
})(CLIPBOARD_HISTORY_PAGE);
