// _shared/ui/hotstring_palette/page/navigation.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Navigation
 * DESCRIPTION:
 * The keys that move among the results and choose one, the same from the field
 * and from the list. The up arrow in an empty field recalls the past searches,
 * most recent first; Tab accepts the first category pill.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE, HotstringPaletteSearch */
(function (page) {
	'use strict';

	var el = page.el;
	var results = page.results;

	/** Recalls the past search one step older (+1) or newer (-1). */
	function recall(step) {
		var next = page.historyAt + step;
		if (next >= page.history.length) return;
		page.historyAt = next;
		setQuery(next < 0 ? '' : page.history[next]);
	}

	/** Puts a query in the field and shows its results from the first. */
	function setQuery(text) {
		page.query = text;
		el('search').value = text;
		page.active = 0;
		page.render();
	}

	/** Moves the active result, from the field or from the list. */
	function moveTo(index, field) {
		page.active = index;
		if (field) page.fieldPoints = true;
		page.render();
	}

	/** The arrows: past searches from an empty field, else the active result. */
	function arrow(step, count, field) {
		if (field && step < 0 && (page.query === '' || page.historyAt >= 0) && page.history.length)
			recall(1);
		else if (field && step > 0 && page.historyAt >= 0) recall(-1);
		else if (count) moveTo((page.active + step + count) % count, field);
		return true;
	}

	/** Tab in the field accepts the first pill, and else leaves it. */
	function acceptPill(field, event) {
		var offered = page.state
			? HotstringPaletteSearch.categorySuggestions(page.state.categories, page.query)
			: [];
		if (!field || event.shiftKey || !offered.length) return false;
		setQuery(HotstringPaletteSearch.acceptCategory(page.query, offered[0]));
		return true;
	}

	// What each key does in the field or the list: whether it took the key.
	var KEYS = {
		ArrowUp: function (count, field) {
			return arrow(-1, count, field);
		},
		ArrowDown: function (count, field) {
			return arrow(1, count, field);
		},
		PageUp: function (count, field) {
			moveTo(0, field);
			return true;
		},
		PageDown: function (count, field) {
			moveTo(count - 1, field);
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
			return acceptPill(field, event);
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

	Object.assign(page, { setQuery: setQuery });
})(HOTSTRING_PALETTE_PAGE);
