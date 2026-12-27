// _shared/ui/hotstring_import/adapters/autohotkey.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — AutoHotkey
 * DESCRIPTION:
 * Reads the hotstrings of an AutoHotkey v1 or v2 script: `:options:trigger::
 * replacement` lines, continuation sections between ( and ), `#Hotstring`
 * default options and simple `Hotstring("::btw", "by the way")` calls.
 *
 * FEATURES & RATIONALE:
 * 1. Options: * expands at once, ? fires inside a word, C is case-sensitive,
 *    R and T send the text raw; O (omit the end character), B0 (keep the
 *    typed trigger), K, P and Z have no in-app twin and are flagged; S and
 *    the send modes change nothing typed; X and a hotstring followed by
 *    code run a script and are skipped.
 * 2. Send syntax: {Enter}, {Tab}, {Left 3}… become in-app key tokens,
 *    {U+00E9} its character, ^ ! + # with a key a {key:…} chord, `n and `t a
 *    line break and a tab; in R or T mode everything is literal text.
 * 3. Hotkeys and remaps are not hotstrings: the shortcut importer reads them.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT, HOTSTRING_IMPORT_PARTS */
HOTSTRING_IMPORT.registerFormat({
	id: 'autohotkey',

	detect(source) {
		return source.files.some(
			(file) =>
				['ahk', 'ah2', 'txt'].includes(file.extension) &&
				/^[ \t]*:[*?A-Za-z0-9 ]*:[^\n:]+::/m.test(file.text)
		)
			? 0.9
			: 0;
	},

	parse(source, ctx, collect) {
		const { autohotkeyHotstrings, autohotkeyUnescape } = HOTSTRING_IMPORT_PARTS;
		for (const file of source.files) {
			if (!['ahk', 'ah2', 'txt'].includes(file.extension)) continue;
			for (const { line, options, trigger, text, broken } of autohotkeyHotstrings(file.text)) {
				const where = `${file.path}:${line}`;
				if (broken) collect.warn(ctx.WARN.UNREADABLE_LINE, where);
				else if (text === null || options.execute) collect.skip(ctx.SKIP.SCRIPT, trigger, where);
				else {
					const body = text.replace(/^\{Raw\}/i, '').replace(/^\{Text\}/i, '');
					const raw = options.raw || body !== text;
					const translated = raw
						? { builder: ctx.output().text(autohotkeyUnescape(body)), skip: null }
						: ctx.syntax('autohotkey', body);
					if (options.ignored) translated.builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
					collect.item({
						trigger,
						builder: translated.builder,
						skip: translated.skip,
						flags: {
							is_word: !options.inside,
							auto_expand: options.auto,
							is_case_sensitive: options.caseSensitive
						},
						category: [],
						where
					});
				}
			}
		}
	}
});
