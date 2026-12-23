// _shared/ui/hotstring_import/adapters/atext.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — aText
 * DESCRIPTION:
 * Reads aText's CSV export (keyword, expansion, name; no header row). aText
 * can also export a « macOS Text Substitutions » property list, which the
 * macOS Text Replacements reader takes; its .atext and JSON files are aText's
 * own and not published, so the how-to page exports CSV.
 *
 * FEATURES & RATIONALE:
 * 1. aText's placeholders are not published either: the text imports as
 *    written, braces kept as braces, and a snippet that relied on one shows
 *    it in the preview for the user to adjust.
 * 2. Never picked by detection alone: an aText CSV looks like any CSV.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'atext',

	detect() {
		return 0;
	},

	parse(source, ctx, collect) {
		const group = source.name.replace(/\.(csv|txt)$/i, '');
		for (const file of source.files)
			ctx.readTable(file, collect, {
				positional: ['trigger', 'output', 'label'],
				category: [group]
			});
	}
});
