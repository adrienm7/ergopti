// _shared/ui/hotstring_import/adapters/csv.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — CSV and TSV
 * DESCRIPTION:
 * Reads any two-column table: a trigger and its text, with an optional
 * header row (trigger, abbreviation, keyword, shortcut… and output, text,
 * expansion, replacement…), an optional label and category column, comma,
 * semicolon, tab or pipe separated, in UTF-8, UTF-16 or Windows-1252.
 *
 * FEATURES & RATIONALE:
 * 1. The fallback for every tool that exports a spreadsheet: it ranks below
 *    a reader that recognizes its tool.
 * 2. A spreadsheet's stray leading apostrophe ('=, '+33…) is removed and the
 *    rows that had one are listed.
 * 3. The text is plain: a brace stays a brace, no placeholder is guessed.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'csv',

	detect(source) {
		if (source.files.length !== 1) return 0;
		const [file] = source.files;
		if (!['csv', 'tsv', 'txt'].includes(file.extension)) return 0;
		const rows = file.text.split(/\r?\n/).filter((line) => line.trim());
		// Most lines split: a broken line or a quoted line break leaves a few whole.
		const split = rows.filter((line) => /[,;\t|]/.test(line)).length;
		return rows.length && split / rows.length >= 0.6 ? 0.3 : 0;
	},

	parse(source, ctx, collect) {
		for (const file of source.files)
			ctx.readTable(file, collect, {
				headers: {
					trigger: [
						'trigger',
						'abbreviation',
						'abbr',
						'keyword',
						'shortcut',
						'snippet abbreviation',
						'déclencheur',
						'abréviation'
					],
					output: [
						'output',
						'replacement',
						'text',
						'expansion',
						'content',
						'plain text',
						'value',
						'phrase',
						'snippet',
						'remplacement',
						'texte'
					],
					label: ['label', 'name', 'description', 'title', 'nom'],
					category: ['category', 'group', 'folder', 'collection', 'section', 'catégorie', 'dossier']
				},
				positional: ['trigger', 'output', 'label'],
				category: []
			});
	}
});
