// _shared/ui/hotstring_import/adapters/macos_text_replacements.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — macOS Text Replacements
 * DESCRIPTION:
 * Reads the « Text Substitutions.plist » file macOS writes when the user drags
 * the replacements out of System Settings > Keyboard > Text Replacements: an
 * array of { phrase, shortcut } dictionaries.
 *
 * FEATURES & RATIONALE:
 * 1. A macOS replacement fires at a word boundary once a space or a
 *    punctuation mark follows: Ergoptia's word trigger with a terminator.
 * 2. The phrase is plain text; a brace in it stays a brace.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'macos_text_replacements',

	detect(source) {
		return source.files.some(
			(file) =>
				file.extension === 'plist' &&
				/<key>shortcut<\/key>/.test(file.text) &&
				/<key>phrase<\/key>/.test(file.text)
		)
			? 0.98
			: 0;
	},

	parse(source, ctx, collect) {
		for (const file of source.files) {
			if (file.extension !== 'plist') continue;
			let rows;
			try {
				rows = ctx.parsePlist(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			if (!Array.isArray(rows)) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			rows.forEach((row, index) => {
				const where = `${file.path}#${index + 1}`;
				if (!row || typeof row !== 'object') return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				collect.item({
					trigger: String(row.shortcut || ''),
					builder: ctx.output().text(String(row.phrase || '')),
					flags: { is_word: true, auto_expand: false },
					category: [],
					where
				});
			});
		}
	}
});
