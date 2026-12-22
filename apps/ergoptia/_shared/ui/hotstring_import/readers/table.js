// _shared/ui/hotstring_import/readers/table.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Table Exports
 * DESCRIPTION:
 * Reads a table export (CSV, TSV, the tab-separated text of the older tools):
 * a header row names the columns when there is one, the reader's column order
 * counts otherwise.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const TABLE_FIELDS = ['trigger', 'output', 'label', 'category', 'html'];

	/** The column index of each field the header names. */
	function headerColumns(header, headers) {
		const columns = {};
		for (const field of TABLE_FIELDS) {
			const names = (headers && headers[field]) || [];
			const index = header.findIndex((cell) => names.includes(cell));
			if (index >= 0) columns[field] = index;
		}
		return columns;
	}

	/** The cells of a row by field, and the fields that lost a stray apostrophe. */
	function readCells(row, columns) {
		const cells = { fixed: [] };
		for (const field of TABLE_FIELDS) {
			const raw = columns[field] === undefined ? undefined : row.cells[columns[field]];
			const cleaned = parts.stripStrayApostrophe(raw === undefined ? '' : raw);
			cells[field] = cleaned.value;
			if (cleaned.fixed) cells.fixed.push(field);
		}
		return cells;
	}

	/** Hands one table row to the collector. */
	function readRow(cells, where, collect, spec) {
		let body = cells.output;
		// A label is shown, never typed: its apostrophe needs no check.
		const typed = ['trigger', 'category', body ? 'output' : 'html'];
		if (!body && cells.html) {
			body = parts.htmlToText(cells.html);
			collect.warn(parts.WARN.RICH_TEXT_FLATTENED, where);
		}
		const translated = spec.translate
			? spec.translate(body)
			: { builder: parts.output().text(body), skip: null };
		if (typed.some((field) => cells.fixed.includes(field)))
			collect.warn(parts.WARN.STRAY_APOSTROPHE, where);
		collect.item({
			trigger: cells.trigger.trim(),
			builder: translated.builder,
			skip: translated.skip,
			flags: spec.flags,
			label: cells.label,
			category: cells.category ? cells.category.split(/\s*[/>\\]\s*/) : spec.category || [],
			where
		});
	}

	/**
	 * Reads a table export (CSV, TSV, the tab-separated text of the older
	 * tools): a header row naming the columns when there is one, the reader's
	 * column order otherwise. Each cell loses a spreadsheet's stray apostrophe;
	 * a row with too few cells is a warning and the next row still imports.
	 * @param {Object} file - The file.
	 * @param {Object} collect - The collector.
	 * @param {Object} spec - { headers: { field: [lowercase names] }, positional: [fields],
	 *   translate(body) -> translate() result, category: [default path], flags }.
	 */
	function readTable(file, collect, spec) {
		const rows = parts.parseDelimited(file.text, parts.guessDelimiter(file.text));
		if (!rows.length) return;
		const columns = headerColumns(
			rows[0].cells.map((cell) => cell.trim().toLowerCase()),
			spec.headers
		);
		const named =
			columns.trigger !== undefined && (columns.output !== undefined || columns.html !== undefined);
		if (!named) spec.positional.forEach((field, index) => (columns[field] = index));
		const needed =
			Math.max(columns.trigger, columns.output === undefined ? columns.html : columns.output) + 1;
		for (const row of named ? rows.slice(1) : rows) {
			const where = `${file.path}:${row.line}`;
			if (row.cells.length < needed) collect.warn(parts.WARN.UNREADABLE_LINE, where);
			else readRow(readCells(row, columns), where, collect, spec);
		}
	}

	Object.assign(parts, { readTable });
})(HOTSTRING_IMPORT_PARTS);
