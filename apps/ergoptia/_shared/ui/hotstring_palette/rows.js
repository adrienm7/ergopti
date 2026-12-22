// _shared/ui/hotstring_palette/rows.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Rows
 * DESCRIPTION:
 * The texts of the palette in the active language and the rows of its list: one
 * per hotstring found, or the pause the search names. Loaded before script.js,
 * which decides what is listed.
 * ==============================================================================
 */

'use strict';
{
	/** The active locale's text of a key, the key itself until the strings land. */
	function t(key) {
		const value = (window._i18n_strings || {})[key];
		return typeof value === 'string' ? value : key;
	}

	/** A text with its {1}, {2} placeholders filled. */
	function fill(key) {
		const args = Array.prototype.slice.call(arguments, 1);
		return t(key).replace(/\{(\d)\}/g, function (whole, at) {
			const value = args[Number(at) - 1];
			return value === undefined ? whole : String(value);
		});
	}

	/** One part of a result row, in the text's own direction. */
	function rowPart(name, text) {
		const part = document.createElement('span');
		part.className = name;
		part.dir = 'auto';
		part.textContent = text;
		return part;
	}

	/**
	 * Draws one result row: its keycap, trigger, text and category.
	 * @param {object} entry
	 * @param {number} index
	 * @param {boolean} active Whether the arrows stand on it.
	 * @param {string|null} keycapText The keys that insert it, null past the ninth.
	 */
	function resultRow(entry, index, active, keycapText) {
		const row = document.createElement('li');
		row.id = 'result-' + index;
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', active ? 'true' : 'false');
		row.className = active ? 'active' : '';
		row.appendChild(rowPart('trigger', entry.trigger));
		row.appendChild(rowPart('output', entry.output));
		row.appendChild(
			rowPart(
				'category',
				entry.personal === true ? t('hotstring_palette.personal') : entry.category_label
			)
		);
		if (keycapText !== null) {
			const keycap = document.createElement('kbd');
			keycap.className = 'keycap';
			keycap.setAttribute('aria-hidden', 'true');
			keycap.textContent = keycapText;
			row.appendChild(keycap);
		}
		return row;
	}

	/** Draws the « pause N » command as the first row when the query is one. */
	function pauseRow(minutes) {
		const row = document.createElement('li');
		row.id = 'result-pause';
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', 'true');
		row.className = 'active command';
		row.textContent = fill('hotstring_palette.pause_offer', minutes);
		return row;
	}

	window.HotstringPaletteRows = { t, fill, resultRow, pauseRow };
}
