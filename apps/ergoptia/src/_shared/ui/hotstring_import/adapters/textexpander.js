// _shared/ui/hotstring_import/adapters/textexpander.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — TextExpander
 * DESCRIPTION:
 * Reads TextExpander groups: the .textexpander file of File > Export Group
 * (an XML property list whose snippetsTE2 array holds abbreviation,
 * plainText, label and snippetType), the CSV of Export Group as CSV
 * (abbreviation, content, label, no header) and the printable HTML export
 * (a table of abbreviation and content, rich text flattened with its links).
 *
 * FEATURES & RATIONALE:
 * 1. snippetType 0 is plain text and 1 formatted text (its plain text is
 *    imported); AppleScript, shell and JavaScript snippets run code and a
 *    picture is an image: they are skipped and listed.
 * 2. abbreviationMode 0 matches the case exactly, 1 ignores it, 2 adapts the
 *    expansion to it (flagged as a look-alike).
 * 3. The group name becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'textexpander',

	detect(source) {
		return source.files.some(
			(file) =>
				(['textexpander', 'xml', 'plist'].includes(file.extension) &&
					/<key>snippetsTE2<\/key>/.test(file.text)) ||
				(['html', 'htm'].includes(file.extension) &&
					/TextExpander/i.test(file.text) &&
					/<table/i.test(file.text))
		)
			? 0.99
			: 0;
	},

	parse(source, ctx, collect) {
		const TYPE_PLAIN = 0;
		const TYPE_RICH = 1;
		const TYPE_PICTURE = 4;
		const CASE_EXACT = 0;
		const CASE_ADAPT = 2;
		const group = source.name.replace(/\.(textexpander|xml|plist|csv|html?)$/i, '');
		for (const file of source.files) {
			if (['html', 'htm'].includes(file.extension)) {
				let index = 0;
				for (const row of file.text.matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/gi)) {
					index++;
					const cells = [...row[1].matchAll(/<td\b[^>]*>([\s\S]*?)<\/td>/gi)].map(
						(cell) => cell[1]
					);
					if (cells.length < 2) continue;
					const translated = ctx.syntax('textexpander', ctx.htmlToText(cells[1]));
					collect.item({
						trigger: ctx.htmlToText(cells[0]).trim(),
						builder: translated.builder,
						skip: translated.skip,
						category: [group],
						where: `${file.path}#${index}`
					});
				}
				continue;
			}
			if (!/<key>snippetsTE2<\/key>/.test(file.text)) continue;
			let document;
			try {
				document = ctx.parsePlist(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			const name = (document.groupInfo && document.groupInfo.groupName) || group;
			(document.snippetsTE2 || []).forEach((snippet, index) => {
				const where = `${file.path}#${index + 1}`;
				if (!snippet || typeof snippet !== 'object')
					return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				const type = Number(snippet.snippetType || 0);
				const trigger = String(snippet.abbreviation || '');
				if (type === TYPE_PICTURE) return collect.skip(ctx.SKIP.IMAGE, trigger, where);
				if (type !== TYPE_PLAIN && type !== TYPE_RICH)
					return collect.skip(ctx.SKIP.SCRIPT, trigger, where);
				if (type === TYPE_RICH) collect.warn(ctx.WARN.RICH_TEXT_FLATTENED, where);
				const translated = ctx.syntax('textexpander', String(snippet.plainText || ''));
				const mode = Number(snippet.abbreviationMode || 0);
				if (mode === CASE_ADAPT) translated.builder.lookalike(ctx.LOOKALIKE.CASE_PROPAGATION);
				collect.item({
					trigger,
					builder: translated.builder,
					skip: translated.skip,
					flags: { is_case_sensitive: mode === CASE_EXACT },
					label: snippet.label || '',
					category: [name],
					where
				});
			});
		}
		for (const file of source.files.filter((candidate) => candidate.extension === 'csv'))
			ctx.readTable(file, collect, {
				positional: ['trigger', 'output', 'label'],
				translate: (body) => ctx.syntax('textexpander', body),
				category: [group]
			});
	}
});
