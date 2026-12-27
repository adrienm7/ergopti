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
	// Looked up by what the file says: no name an object inherits may answer.
	const MODIFIERS = {
		__proto__: null,
		uppercase: 'upper',
		lowercase: 'lower',
		capitals: 'title',
		trim: 'trim'
	};
	const STYLES = new Set(['short', 'medium', 'long', 'full']);
	const UNITS = { Y: 'y', M: 'm', D: 'd', h: 'h', m: 'min', s: 's' };
	const pattern =
		/\{(clipboard|cursor|date|time|datetime|isodate|random|snippet)((?:\.\w+)*)((?:\s+[+-]\d+[YMDhms])*)(?::([^{}]*))?\}/g;

	/** {clipboard} and {clipboard:N}, the Nth entry of the history. */
	const clipboard = (builder, piped, argument) => {
		if (argument === undefined || argument === '0') builder.variable(`clipboard${piped}`);
		else if (/^\d+$/.test(argument)) {
			builder.variable(`clipboard_history:${argument}${piped}`);
			builder.lookalike(ctx.LOOKALIKE.CLIPBOARD_HISTORY);
		} else return ctx.SKIP.UNSUPPORTED_VARIABLE;
		return true;
	};

	/** {random:UUID} and {random:a,b,c}. */
	const random = (builder, argument) => {
		if (argument && argument.toUpperCase() === 'UUID') builder.variable('uuid');
		else if (argument && argument.includes(','))
			builder.variable('choose', argument.split(',').map(ctx.escapeArgument).join('|'), true);
		else return ctx.SKIP.UNSUPPORTED_VARIABLE;
		return true;
	};

	/** {date}, {time}, {datetime} and {isodate}, with their shift and format. */
	const date = (builder, name, arithmetic, argument) => {
		const offset = [...arithmetic.matchAll(/([+-]\d+)([YMDhms])/g)]
			.map((match) => match[1] + UNITS[match[2]])
			.join('');
		const variable = name === 'isodate' ? 'date' : name;
		if (name === 'isodate' && argument === undefined)
			builder.variable(variable, offset ? `${offset},YYYY-MM-DD` : 'YYYY-MM-DD', true);
		else if (argument === undefined || STYLES.has(argument)) {
			if (argument !== undefined) builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
			builder.variable(variable, offset || undefined, true);
		} else builder.date(variable, argument, 'icu', offset);
		return true;
	};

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
		if (name === 'clipboard') return clipboard(builder, piped, argument);
		if (name === 'random') return random(builder, argument);
		return date(builder, name, arithmetic, argument);
	});
});

(function () {
	'use strict';

	/** The info.plist of each folder: the prefix and the suffix of its keywords. */
	function folderInfos(source, ctx, collect) {
		const folders = new Map();
		for (const file of source.files) {
			if (file.name !== 'info.plist') continue;
			try {
				folders.set(file.path.slice(0, -'info.plist'.length), ctx.parsePlist(file.text));
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
			}
		}
		return folders;
	}

	/** The snippet a JSON file holds, or null. */
	function snippetOf(file) {
		try {
			return JSON.parse(file.text).alfredsnippet || null;
		} catch (_) {
			return null;
		}
	}

	/** The collector entry of one snippet. */
	function entryOf(snippet, info, ctx) {
		const keyword = String(snippet.keyword || '');
		const translated = ctx.syntax('alfred', String(snippet.snippet || ''));
		const manual = snippet.dontautoexpand === true;
		return {
			trigger: keyword
				? `${info.snippetkeywordprefix || ''}${keyword}${info.snippetkeywordsuffix || ''}`
				: '',
			builder: translated.builder,
			skip: translated.skip,
			// Alfred matches a keyword with its capitalisation.
			flags: { is_word: manual, auto_expand: !manual, is_case_sensitive: true },
			label: snippet.name || ''
		};
	}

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
			const folders = folderInfos(source, ctx, collect);
			const exported = source.name.replace(/\.alfredsnippets$/i, '');
			for (const file of source.files) {
				if (file.extension !== 'json') continue;
				const snippet = snippetOf(file);
				if (!snippet) {
					collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
					continue;
				}
				const folder = file.path.slice(0, file.path.lastIndexOf('/') + 1);
				const collection = folder ? folder.replace(/\/$/, '').split('/').pop() : exported;
				collect.item(
					Object.assign(entryOf(snippet, folders.get(folder) || {}, ctx), {
						category: collection ? [collection] : [],
						where: file.path
					})
				);
			}
		}
	});
})();
