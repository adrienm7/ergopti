// _shared/ui/hotstring_import/readers/table_row.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Rows of a Table
 * DESCRIPTION:
 * Hands one row of a table export to the collector: its cells by field,
 * without the apostrophe a spreadsheet adds, and its text without its
 * formatting.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const TABLE_FIELDS = ['trigger', 'output', 'label', 'category', 'html'];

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

	Object.assign(parts, { TABLE_FIELDS, readCells, readRow });
})(HOTSTRING_IMPORT_PARTS);
