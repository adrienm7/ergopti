// _shared/ui/hotstring_palette/page/actions_menu.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Keys of the Actions Menu
 * DESCRIPTION:
 * Moves among the actions of a result and carries one out, with the keys or a
 * pointer.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	/** Moves the focus to one action of the open panel. */
	function focusAction(index) {
		var items = el('action-list').children;
		page.panelActive = (index + items.length) % items.length;
		Array.prototype.forEach.call(items, function (item, at) {
			item.tabIndex = at === page.panelActive ? 0 : -1;
		});
		items[page.panelActive].focus();
	}

	// What each key of the menu does.
	var KEYS = {
		ArrowDown: function () {
			focusAction(page.panelActive + 1);
		},
		ArrowUp: function () {
			focusAction(page.panelActive - 1);
		},
		Home: function () {
			focusAction(0);
		},
		End: function () {
			focusAction(-1);
		},
		ArrowLeft: page.closeActions
	};

	el('action-list').addEventListener('keydown', function (event) {
		var chosen = event.key === 'Enter' || event.key === ' ';
		if (!chosen && !Object.prototype.hasOwnProperty.call(KEYS, event.key)) return;
		event.preventDefault();
		if (chosen) page.act(event.target.dataset.action, page.panel);
		else KEYS[event.key]();
	});
	el('action-list').addEventListener('click', function (event) {
		var item = event.target.closest('[role="menuitem"]');
		if (item) page.act(item.dataset.action, page.panel);
	});
})(HOTSTRING_PALETTE_PAGE);
