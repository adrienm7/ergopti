// _shared/ui/hotstring_palette/page/movement.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Movement
 * DESCRIPTION:
 * Moves the active result, recalls a past search, and puts a query in the
 * field.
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

	Object.assign(page, { setQuery: setQuery, moveTo: moveTo, arrow: arrow, acceptPill: acceptPill });
})(HOTSTRING_PALETTE_PAGE);
