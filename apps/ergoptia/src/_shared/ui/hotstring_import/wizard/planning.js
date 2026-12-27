// _shared/ui/hotstring_import/wizard/planning.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Planning
 * DESCRIPTION:
 * Reads every source with its format again and plans the import with the
 * answers the user gave so far.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { state, t } = parts;

	/** Reads a source, without the rows left out and with the triggers the user chose. */
	function readSource({ source, format }) {
		const result = format ? HOTSTRING_IMPORT.parse(source, format) : HOTSTRING_IMPORT.parse(source);
		if (!result.format) return result;
		result.items = result.items.filter(
			(item) => !state.excluded.has(parts.rowKey(result.source, item))
		);
		for (const item of result.items) {
			// Two sources may bear one name: the row belongs to the source itself.
			item.from = source;
			item.key = parts.rowKey(result.source, item);
			if (state.renamed.has(item.key)) item.trigger = state.renamed.get(item.key);
		}
		return result;
	}

	/** The rows of a plan, each under its source and its place in that source. */
	function rowsBySource(planned) {
		const sources = new Map();
		for (const row of planned.groups.flatMap((group) => group.rows)) {
			if (!sources.has(row.item.from)) sources.set(row.item.from, new Map());
			const rows = sources.get(row.item.from);
			if (!rows.has(row.item.key)) rows.set(row.item.key, []);
			rows.get(row.item.key).push(row);
		}
		return sources;
	}

	/**
	 * A resolution the user chose survives a redraw on the same row of the same
	 * source, wherever that row now is, and is never handed to another one.
	 */
	function keepResolutions(previous) {
		const before = rowsBySource(previous);
		for (const [source, rows] of rowsBySource(state.planned))
			for (const [key, twins] of rows) {
				const chosen = (before.has(source) && before.get(source).get(key)) || [];
				twins.forEach((row, index) => {
					if (chosen[index] && chosen[index].status === row.status)
						row.resolution = chosen[index].resolution;
				});
			}
	}

	function defaultCategory() {
		const value = document.getElementById('import-category').value.trim();
		return value || t('import.default_category');
	}

	/** Reparses every source with its format and redraws the preview. */
	function refresh() {
		const results = state.sources.filter((entry) => !entry.remap).map(readSource);
		const previous = state.planned;
		state.planned = HOTSTRING_IMPORT.plan(results, HotstringEditorPort.data(), {
			defaultCategory: defaultCategory()
		});
		if (previous) keepResolutions(previous);
		parts.draw();
	}

	Object.assign(parts, { refresh });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
