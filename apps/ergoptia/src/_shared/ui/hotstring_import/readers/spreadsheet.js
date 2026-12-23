// _shared/ui/hotstring_import/readers/spreadsheet.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Spreadsheet Habits
 * DESCRIPTION:
 * What a table export brings with it: the delimiter to guess and the
 * apostrophe a spreadsheet adds before a cell.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const DELIMITER_SAMPLE_CHARS = 8192;

	/**
	 * Picks the delimiter of a table: the one whose parse (quotes honoured)
	 * splits most rows into the same number of columns, the wider table on a
	 * tie, tab first. A broken row or a quoted line break never decides alone.
	 * @param {string} text - The text.
	 * @returns {string} The delimiter.
	 */
	function guessDelimiter(text) {
		const sample = text.slice(0, DELIMITER_SAMPLE_CHARS);
		let best = { delimiter: ',', share: 0, columns: 0 };
		for (const delimiter of ['\t', ';', ',', '|']) {
			const rows = parts.parseDelimited(sample, delimiter);
			const counts = new Map();
			for (const row of rows)
				if (row.cells.length > 1)
					counts.set(row.cells.length, (counts.get(row.cells.length) || 0) + 1);
			if (!counts.size) continue;
			const [columns, hits] = [...counts.entries()].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0];
			const share = hits / rows.length;
			if (share > best.share || (share === best.share && columns > best.columns))
				best = { delimiter, share, columns };
		}
		return best.delimiter;
	}

	/**
	 * Removes the apostrophe a spreadsheet puts before a cell so it is not read
	 * as a formula or a number ('=, '+, '-, '@, '0…). Exports written by Excel,
	 * LibreOffice and Google Sheets keep it; a trigger « '+tel » never fires.
	 * @param {string} value - The cell.
	 * @returns {{value: string, fixed: boolean}} The cell without it.
	 */
	function stripStrayApostrophe(value) {
		if (/^'[=+\-@0-9]/.test(value)) return { value: value.slice(1), fixed: true };
		return { value, fixed: false };
	}

	Object.assign(parts, { guessDelimiter, stripStrayApostrophe });
})(HOTSTRING_IMPORT_PARTS);
