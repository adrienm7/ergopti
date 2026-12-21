// _shared/ui/hotstring_import/adapters/autokey.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — AutoKey
 * DESCRIPTION:
 * Reads an AutoKey data folder (Linux, ~/.config/autokey/data): each phrase is
 * a text file beside its hidden .<name>.json description (abbreviations,
 * immediate, triggerInside, ignoreCase); scripts are Python files.
 *
 * FEATURES & RATIONALE:
 * 1. Folders become categories; a phrase with several abbreviations imports
 *    once per abbreviation.
 * 2. Macros: <cursor> places the caret and <date format="…"> (strftime) is
 *    a date; <script>, <file> and <system> run code or read the disk, and
 *    the phrase is skipped and listed. A Python script is skipped too.
 * 3. A phrase bound to a hotkey only, without an abbreviation, is listed as
 *    having no trigger.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'autokey',

	detect(source) {
		return source.files.some(
			(file) =>
				/(^|\/)\.[^/]+\.json$/.test(file.path) &&
				/"abbreviation"\s*:/.test(file.text) &&
				/"type"\s*:\s*"(phrase|script)"/.test(file.text)
		)
			? 0.95
			: 0;
	},

	parse(source, ctx, collect) {
		const byPath = new Map(source.files.map((file) => [file.path, file]));
		for (const file of source.files) {
			const sidecar = /^(.*?)(?:^|\/)\.([^/]+)\.json$/.exec(file.path);
			if (!sidecar || /(^|\/)\.folder\.json$/.test(file.path)) continue;
			const folder = file.path.includes('/') ? file.path.slice(0, file.path.lastIndexOf('/')) : '';
			const where = file.path;
			let meta;
			try {
				meta = JSON.parse(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				continue;
			}
			const name = sidecar[2];
			const abbreviation = meta.abbreviation || {};
			const triggers = Array.isArray(abbreviation.abbreviations) ? abbreviation.abbreviations : [];
			const category = folder.split('/').filter((segment) => segment && segment !== 'data');
			if (meta.type === 'script') {
				collect.skip(ctx.SKIP.SCRIPT, triggers[0] || meta.description || name, where);
				continue;
			}
			const body = byPath.get(`${folder ? folder + '/' : ''}${name}.txt`);
			if (!body) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				continue;
			}
			const translated = ctx.translate(
				body.text,
				/<(cursor|date|script|file|system)\b([^>]*)>/g,
				(found, builder) => {
					if (found[1] === 'cursor') {
						builder.cursor();
						return true;
					}
					if (found[1] === 'date') {
						const format = /format\s*=\s*"([^"]*)"/.exec(found[2]);
						builder.date('date', format ? format[1] : '%c', 'strftime');
						return true;
					}
					return ctx.SKIP.SCRIPT;
				}
			);
			if (!triggers.length) {
				collect.skip(ctx.SKIP.NO_TRIGGER, meta.description || name, where);
				continue;
			}
			for (const trigger of triggers)
				collect.item({
					trigger: String(trigger),
					builder: translated.builder,
					skip: translated.skip,
					flags: {
						is_word: abbreviation.triggerInside !== true,
						auto_expand: abbreviation.immediate === true,
						is_case_sensitive: abbreviation.ignoreCase === false
					},
					label: meta.description || name,
					category,
					where
				});
		}
	}
});
