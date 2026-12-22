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
HOTSTRING_IMPORT.registerSyntax('autokey', (body, ctx) =>
	ctx.translate(body, /<(cursor|date|script|file|system)\b([^>]*)>/g, (found, builder) => {
		if (found[1] === 'cursor') builder.cursor();
		else if (found[1] === 'date') {
			const format = /format\s*=\s*"([^"]*)"/.exec(found[2]);
			builder.date('date', format ? format[1] : '%c', 'strftime');
		} else return ctx.SKIP.SCRIPT;
		return true;
	})
);

(function () {
	'use strict';

	/** The description file of a snippet, or null (a warning) when it cannot be read. */
	function readMeta(file, ctx, collect) {
		try {
			const meta = JSON.parse(file.text);
			if (meta) return meta;
		} catch (_) {
			// Reported below, as an empty description is.
		}
		collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
		return null;
	}

	/** Hands the triggers of one description to the collector. */
	function readSnippet({ meta, name, folder, body, where }, ctx, collect) {
		const abbreviation = meta.abbreviation || {};
		const triggers = Array.isArray(abbreviation.abbreviations) ? abbreviation.abbreviations : [];
		const label = meta.description || name;
		if (meta.type === 'script') return collect.skip(ctx.SKIP.SCRIPT, triggers[0] || label, where);
		if (!body) return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
		const translated = ctx.syntax('autokey', body.text);
		if (!triggers.length) return collect.skip(ctx.SKIP.NO_TRIGGER, label, where);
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
				label,
				category: folder.split('/').filter((segment) => segment && segment !== 'data'),
				where
			});
	}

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
				const meta = readMeta(file, ctx, collect);
				if (!meta) continue;
				const name = sidecar[2];
				const folder = file.path.slice(0, Math.max(0, file.path.lastIndexOf('/')));
				const body = byPath.get(`${folder ? folder + '/' : ''}${name}.txt`);
				readSnippet({ meta, name, folder, body, where: file.path }, ctx, collect);
			}
		}
	});
})();
