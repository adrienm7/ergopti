// _shared/ui/emoji_picker/page/host.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — Host Messages
 * DESCRIPTION:
 * Accepts the state of the host, for this page's session only, and draws the
 * page once both the state and the emojis are there.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	/**
	 * Accepts the host's state: the first one after « ready », or the answer to
	 * something it refused.
	 * @param {object} message - { session, recents: the emojis written last, most: how
	 *   many are kept, tone: 0 to 5, names: the emojis' names in the user's language
	 *   (a file of data/locales/), notice?: the text key of a refusal }.
	 */
	window.receiveEmojiPicker = function (message) {
		if (!message || typeof message.session !== 'string' || !Array.isArray(message.recents)) return;
		if (page.state && message.session !== page.state.session) return;
		var first = page.state === null;
		page.state = message;
		page.busy = false;
		if (first) {
			page.catalogue.addNames(message.names);
			page.drawGroups();
			el('search').focus();
		}
		page.drawTones();
		page.render();
	};
	window.__hostBridgeResponse = function (bridge, base64, payload) {
		if (bridge === 'emoji_picker_bridge')
			window.receiveEmojiPicker(decodeHostBridgeResponse(base64, payload));
	};

	document.addEventListener('i18n:applied', function () {
		if (!page.state) return;
		page.drawGroups();
		page.drawTones();
		page.render();
	});
})(EMOJI_PICKER_PAGE);
