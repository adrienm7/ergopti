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
			item.key = parts.rowKey(result.source, item);
			if (state.renamed.has(item.key)) item.trigger = state.renamed.get(item.key);
		}
		return result;
	}

	/** A resolution the user chose survives a redraw of the same rows. */
	function keepResolutions(previous) {
		state.planned.groups.forEach((group, groupIndex) =>
			group.rows.forEach((row, rowIndex) => {
				const before = previous.groups[groupIndex] && previous.groups[groupIndex].rows[rowIndex];
				if (before && before.item.trigger === row.item.trigger && row.status === before.status)
					row.resolution = before.resolution;
			})
		);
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
