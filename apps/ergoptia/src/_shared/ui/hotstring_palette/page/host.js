// _shared/ui/hotstring_palette/page/host.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Host Messages
 * DESCRIPTION:
 * Accepts the catalogue and the answers of the host, for this page's session
 * only.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE, HotstringChoice */
(function (page) {
	'use strict';

	var el = page.el;

	/** Turns the page into the list of results one trigger holds, once. */
	function openChoiceList(message) {
		if (page.choiceList || page.state) return;
		page.choiceList = HotstringChoice.open(message, {
			post: page.post,
			text: page.t,
			digits: function () {
				return page.digits;
			}
		});
		page.loadDigits(message.keys, page.choiceList.render);
		page.choiceList.render();
	}

	/**
	 * Accepts the host's state for this page's session: the catalogue on ready,
	 * or the answer to an action it refused.
	 * @param {object} message - { session, entries, categories, history, keys:
	 *   { modifier: "ctrl"|"meta", modifier_label, digits? }, clipboard?:
	 *   { text?, concealed? }, query?, notice? }; the history and the query are
	 *   read from the first state only. One with mode: "choose" asks for the short
	 *   list instead (choice_list.js).
	 */
	window.receiveHotstringPalette = function (message) {
		if (!message || typeof message.session !== 'string' || !Array.isArray(message.entries)) return;
		if (message.mode === 'choose') {
			openChoiceList(message);
			return;
		}
		if (page.state && message.session !== page.state.session) return;
		var first = page.state === null;
		page.state = message;
		page.busy = false;
		if (first) {
			page.history = Array.isArray(message.history) ? message.history.slice() : [];
			if (typeof message.query === 'string') {
				page.query = message.query;
				el('search').value = page.query;
			}
			page.loadDigits(message.keys, page.render);
		}
		page.renderHint();
		page.render();
		if (el('create').hidden && !page.panel) el('search').focus();
	};
	window.__hostBridgeResponse = function (bridge, base64, payload) {
		if (bridge === 'hotstring_palette_bridge')
			window.receiveHotstringPalette(decodeHostBridgeResponse(base64, payload));
	};
})(HOTSTRING_PALETTE_PAGE);
