// _shared/ui/hotstring_import/adapters/alfred.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Alfred
 * DESCRIPTION:
 * Reads Alfred snippet collections (macOS): an exported .alfredsnippets file
 * (a ZIP) or the collection folders of Alfred.alfredpreferences/snippets.
 * Each snippet is a JSON file { alfredsnippet: { keyword, snippet, name,
 * dontautoexpand } }; a collection's info.plist may add a keyword prefix and
 * suffix (snippetkeywordprefix, snippetkeywordsuffix) to all its keywords.
 *
 * FEATURES & RATIONALE:
 * 1. The collection becomes the category.
 * 2. Placeholders: {clipboard} and {clipboard:N} (N > 0 is the history) with
 *    the .trim .uppercase .lowercase .capitals modifiers, {cursor}, {date},
 *    {time}, {datetime}, {isodate} with a style or an ICU pattern and their
 *    arithmetic ({date +1D}), {random:UUID}, {random:A,B,C}; {snippet:…}
 *    nests another snippet and is skipped and listed.
 * 3. Alfred expands a keyword as soon as it is typed and with its
 *    capitalisation; a snippet marked « don't auto-expand » is imported for a
 *    terminator.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('alfred', (body, ctx) => {
	const MODIFIERS = { uppercase: 'upper', lowercase: 'lower', capitals: 'title', trim: 'trim' };
	const STYLES = new Set(['short', 'medium', 'long', 'full']);
	const UNITS = { Y: 'y', M: 'm', D: 'd', h: 'h', m: 'min', s: 's' };
	const pattern =
		/\{(clipboard|cursor|date|time|datetime|isodate|random|snippet)((?:\.\w+)*)((?:\s+[+-]\d+[YMDhms])*)(?::([^{}]*))?\}/g;
	return ctx.translate(body, pattern, (found, builder) => {
		const [, name, dotted, arithmetic, argument] = found;
		const filters = dotted
			.split('.')
			.filter(Boolean)
			.map((modifier) => MODIFIERS[modifier]);
		if (filters.some((filter) => !filter)) return ctx.SKIP.UNSUPPORTED_VARIABLE;
		const piped = filters.map((filter) => '|' + filter).join('');
		if (name === 'cursor') {
			builder.cursor();
			return true;
		}
		if (name === 'snippet') return ctx.SKIP.NESTED_SNIPPET;
		if (name === 'clipboard') {
			if (argument === undefined || argument === '0') builder.variable(`clipboard${piped}`);
			else if (/^\d+$/.test(argument)) {
				builder.variable(`clipboard_history:${argument}${piped}`);
				builder.lookalike(ctx.LOOKALIKE.CLIPBOARD_HISTORY);
			} else return ctx.SKIP.UNSUPPORTED_VARIABLE;
			return true;
		}
		if (name === 'random') {
			if (argument && argument.toUpperCase() === 'UUID') builder.variable('uuid');
			else if (argument && argument.includes(','))
				builder.variable('choose', argument.split(',').map(ctx.escapeArgument).join('|'), true);
			else return ctx.SKIP.UNSUPPORTED_VARIABLE;
			return true;
		}
		const offset = [...arithmetic.matchAll(/([+-]\d+)([YMDhms])/g)]
			.map((match) => match[1] + UNITS[match[2]])
			.join('');
		const variable = name === 'isodate' ? 'date' : name;
		if (name === 'isodate' && argument === undefined) {
			builder.variable(variable, offset ? `${offset},YYYY-MM-DD` : 'YYYY-MM-DD', true);
			return true;
		}
		if (argument === undefined || STYLES.has(argument)) {
			if (argument !== undefined) builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
			if (offset) builder.variable(variable, offset, true);
			else builder.variable(variable);
			return true;
		}
		const translated = ctx.translateDate(argument, 'icu');
		translated.lookalikes.forEach((code) => builder.lookalike(code));
		const format = translated.format.replace(/[\\{}|,=~]/g, (character) => '\\' + character);
		builder.variable(variable, offset ? `${offset},${format}` : format, true);
		return true;
	});
});

HOTSTRING_IMPORT.registerFormat({
	id: 'alfred',

	detect(source) {
		return source.files.some(
			(file) => file.extension === 'json' && /"alfredsnippet"\s*:/.test(file.text)
		)
			? 0.99
			: 0;
	},

	parse(source, ctx, collect) {
		const folders = new Map();
		for (const file of source.files) {
			if (file.name !== 'info.plist') continue;
			try {
				folders.set(file.path.slice(0, -'info.plist'.length), ctx.parsePlist(file.text));
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
			}
		}
		const exported = source.name.replace(/\.alfredsnippets$/i, '');
		for (const file of source.files) {
			if (file.extension !== 'json') continue;
			let snippet;
			try {
				snippet = JSON.parse(file.text).alfredsnippet;
			} catch (_) {
				snippet = null;
			}
			if (!snippet) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			const folder = file.path.includes('/')
				? file.path.slice(0, file.path.lastIndexOf('/') + 1)
				: '';
			const info = folders.get(folder) || {};
			const collection = folder ? folder.replace(/\/$/, '').split('/').pop() : exported;
			const keyword = String(snippet.keyword || '');
			const translated = ctx.syntax('alfred', String(snippet.snippet || ''));
			const manual = snippet.dontautoexpand === true;
			collect.item({
				trigger: keyword
					? `${info.snippetkeywordprefix || ''}${keyword}${info.snippetkeywordsuffix || ''}`
					: '',
				builder: translated.builder,
				skip: translated.skip,
				// Alfred matches a keyword with its capitalisation.
				flags: { is_word: manual, auto_expand: !manual, is_case_sensitive: true },
				label: snippet.name || '',
				category: collection ? [collection] : [],
				where: file.path
			});
		}
	}
});
