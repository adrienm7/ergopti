// _shared/ui/hotstring_palette/page/rows.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Rows
 * DESCRIPTION:
 * Draws one result, or the « pause N » command, without parsing user text as
 * HTML.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var fill = page.fill;
	var t = page.t;

	// A longer output is cut here, its start telling one result from another.
	var OUTPUT_PREVIEW_CHARS = 120;

	/**
	 * Gives an element its class and text; user text keeps its own direction. The
	 * caller creates the element, so the semantic markup gate reads which tag it is.
	 */
	function part(node, className, text, isolated) {
		node.className = className;
		node.textContent = text;
		if (isolated) node.dir = 'auto';
		return node;
	}

	/** An option of the results list. */
	function option(id, selected, className) {
		var row = document.createElement('li');
		row.id = id;
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', selected ? 'true' : 'false');
		row.className = className;
		return row;
	}

	/** Draws one result row: its keycap, trigger, text and category. */
	function resultRow(entry, index) {
		var chosen = index === page.active;
		var row = option('result-' + index, chosen, chosen ? 'active' : '');
		var output = String(entry.output);
		if (output.length > OUTPUT_PREVIEW_CHARS) output = output.slice(0, OUTPUT_PREVIEW_CHARS) + '…';
		var category = entry.personal === true ? t('hotstring_palette.personal') : entry.category_label;
		row.appendChild(part(document.createElement('span'), 'trigger', entry.trigger, true));
		row.appendChild(part(document.createElement('span'), 'output', output, true));
		row.appendChild(part(document.createElement('span'), 'category', category));
		if (index < page.digits.length) {
			var keycap = part(
				document.createElement('kbd'),
				'keycap',
				page.state.keys.modifier_label + page.digits[index]
			);
			keycap.setAttribute('aria-hidden', 'true');
			row.appendChild(keycap);
		}
		return row;
	}

	/** Draws the « pause N » command as the first row when the query is one. */
	function pauseRow(minutes) {
		var row = option('result-pause', true, 'active command');
		row.textContent = fill('hotstring_palette.pause_offer', minutes);
		return row;
	}

	Object.assign(page, { resultRow: resultRow, pauseRow: pauseRow });
})(HOTSTRING_PALETTE_PAGE);
