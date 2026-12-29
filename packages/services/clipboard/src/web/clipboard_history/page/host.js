// _shared/ui/clipboard_history/page/host.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Host Messages
 * DESCRIPTION:
 * Accepts the copies and the answers of the host, for this page's session only.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE, ClipboardKinds, ClipboardLinks, decodeHostBridgeResponse */
(function (page) {
	'use strict';

	var el = page.el;

	/** Forgets what the page held of copies that are gone. */
	function keepOnly(clips) {
		var ids = new Set(
			clips.map(function (clip) {
				return clip.id;
			})
		);
		page.chosen = page.chosen.filter(function (id) {
			return ids.has(id);
		});
		Array.from(page.pictures.keys()).forEach(function (id) {
			if (!ids.has(id)) page.pictures.delete(id);
		});
	}

	/** The active copy was removed: the next one of the list takes its place. */
	function nextActive(before, clips) {
		var still = clips.some(function (clip) {
			return clip.id === page.active;
		});
		if (still) return;
		var at = before.findIndex(function (clip) {
			return clip.id === page.active;
		});
		var after = page.copies();
		page.active = after.length ? after[Math.max(0, Math.min(at, after.length - 1))].id : null;
	}

	/**
	 * Accepts a state of the host for this page's session, or a picture it asked.
	 * @param {object} message - { session, clips, usage, clean, undo, keys: {
	 *   modifier: "ctrl"|"meta", modifier_label, digits? }, notice?, rules? }, the
	 *   rules (clipboard.json) in the first one; or { session, picture: { id, url } }.
	 */
	window.receiveClipboardHistory = function (message) {
		if (!message || typeof message.session !== 'string') return;
		if (page.state && message.session !== page.state.session) return;
		if (message.picture) {
			page.pictures.set(message.picture.id, message.picture.url);
			page.render();
			return;
		}
		if (!Array.isArray(message.clips)) return;
		var first = page.rules === null;
		if (first) {
			var kinds = ClipboardKinds.open(message.rules);
			page.rules = {
				data: message.rules,
				kinds: Object.assign({ lengthOf: ClipboardKinds.lengthOf }, kinds),
				clean: ClipboardLinks.open(message.rules)
			};
			page.join = message.rules.joins[0];
		}
		var before = first ? [] : page.copies();
		page.state = message;
		page.busy = false;
		keepOnly(message.clips);
		nextActive(before, message.clips);
		page.render();
		// A button the answer hid must not leave the focus nowhere.
		if (first || document.activeElement === document.body) el('search').focus();
	};
	window.__hostBridgeResponse = function (bridge, base64, payload) {
		if (bridge === 'clipboard_history_bridge')
			window.receiveClipboardHistory(decodeHostBridgeResponse(base64, payload));
	};
})(CLIPBOARD_HISTORY_PAGE);
