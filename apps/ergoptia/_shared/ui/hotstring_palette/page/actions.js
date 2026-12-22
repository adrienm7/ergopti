// _shared/ui/hotstring_palette/page/actions.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Actions of a Result
 * DESCRIPTION:
 * The menu → opens on a result: insert, copy, edit or share.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var el = page.el;
	var fill = page.fill;
	var results = page.results;
	var t = page.t;

	// The actions → offers for one result, in its order, with their labels.
	var ACTIONS = [
		{ action: 'insert', key: 'hotstring_palette.action.insert' },
		{ action: 'copy', key: 'hotstring_palette.action.copy' },
		{ action: 'edit', key: 'hotstring_palette.action.edit' },
		{ action: 'share', key: 'hotstring_palette.action.share' }
	];

	/** Opens the actions of the active result and moves the focus there. */
	function openActions() {
		var entry = results()[page.active];
		if (!entry) return;
		page.panel = entry;
		page.panelActive = 0;
		el('actions-title').textContent = fill('hotstring_palette.actions_label', entry.trigger);
		var list = el('action-list');
		list.textContent = '';
		ACTIONS.forEach(function (offer, index) {
			var item = document.createElement('li');
			item.setAttribute('role', 'menuitem');
			item.tabIndex = index === 0 ? 0 : -1;
			item.dataset.action = offer.action;
			item.textContent = t(offer.key);
			list.appendChild(item);
		});
		el('actions').hidden = false;
		list.firstChild.focus();
	}

	/** Closes the actions and gives the focus back to the field. */
	function closeActions() {
		page.panel = null;
		el('actions').hidden = true;
		el('search').focus();
	}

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
		ArrowLeft: closeActions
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

	Object.assign(page, { openActions: openActions, closeActions: closeActions });
})(HOTSTRING_PALETTE_PAGE);
