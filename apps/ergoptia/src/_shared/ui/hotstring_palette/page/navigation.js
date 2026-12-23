// _shared/ui/hotstring_palette/page/navigation.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Navigation
 * DESCRIPTION:
 * The keys that move among the results and choose one, the same from the field
 * and from the list. The up page.arrow in an empty field recalls the past searches,
 * most recent first; Tab accepts the first category pill.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var el = page.el;
	var results = page.results;

	// What each key does in the field or the list: whether it took the key.
	var KEYS = {
		ArrowUp: function (count, field) {
			return page.arrow(-1, count, field);
		},
		ArrowDown: function (count, field) {
			return page.arrow(1, count, field);
		},
		PageUp: function (count, field) {
			page.moveTo(0, field);
			return true;
		},
		PageDown: function (count, field) {
			page.moveTo(count - 1, field);
			return true;
		},
		// Home and End stay the caret's in the field.
		Home: function (count, field) {
			return !field && KEYS.PageUp(count, field);
		},
		End: function (count, field) {
			return !field && KEYS.PageDown(count, field);
		},
		ArrowRight: function (count, field) {
			var input = el('search');
			if (!count || (field && input.selectionStart !== input.value.length)) return false;
			page.openActions();
			return true;
		},
		Tab: function (count, field, event) {
			return page.acceptPill(field, event);
		},
		Enter: function () {
			page.choose();
			return true;
		},
		' ': function (count, field) {
			return !field && KEYS.Enter();
		}
	};

	/** The same keys from the field and from the list. */
	function navigate(event) {
		if (event.isComposing || event.keyCode === 229) return;
		if (!Object.prototype.hasOwnProperty.call(KEYS, event.key)) return;
		var field = event.currentTarget === el('search');
		if (KEYS[event.key](results().length, field, event)) event.preventDefault();
	}
	el('search').addEventListener('keydown', navigate);
	el('results').addEventListener('keydown', navigate);
})(HOTSTRING_PALETTE_PAGE);
