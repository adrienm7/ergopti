// _shared/ui/hotstring_palette/page/choice.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Choices
 * DESCRIPTION:
 * Sends what the user chose, once until the host answers: an action on a
 * result, a timed pause, or nothing.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE, HotstringPaletteSearch */
(function (page) {
	'use strict';

	var pauseWords = page.pauseWords;
	var post = page.post;
	var results = page.results;

	/**
	 * Sends one action for a result, with the history this search joins.
	 * @param {string} action insert, copy, edit or share.
	 * @param {object} entry
	 */
	function act(action, entry) {
		if (page.busy || !page.state || !entry) return;
		page.busy = true;
		page.history = HotstringPaletteSearch.remember(page.history, page.query);
		post({ action: action, session: page.state.session, id: entry.id, history: page.history });
	}

	/** Inserts the active result, or starts the pause the query names. */
	function choose() {
		if (page.busy || !page.state) return;
		var minutes = HotstringPaletteSearch.pauseMinutes(page.query, pauseWords());
		if (minutes !== null) {
			page.busy = true;
			post({
				action: 'pause',
				session: page.state.session,
				minutes: minutes,
				history: page.history
			});
			return;
		}
		act('insert', results()[page.active]);
	}

	/** Closes without inserting; the host restores a trigger the palette replaced. */
	function cancel() {
		if (page.busy) return;
		page.busy = true;
		post({
			action: 'cancel',
			session: page.state ? page.state.session : '',
			history: page.history
		});
	}

	Object.assign(page, { act: act, choose: choose, cancel: cancel });
})(HOTSTRING_PALETTE_PAGE);
