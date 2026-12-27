// _shared/ui/hotstring_import/adapters/raycast.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Raycast
 * DESCRIPTION:
 * Reads the JSON file Raycast writes from Snippets > Export Snippets: an array
 * of { name, text, keyword }.
 *
 * FEATURES & RATIONALE:
 * 1. Placeholders: {clipboard} with an offset (the history), {cursor},
 *    {selection}, {uuid}, {date}, {time}, {datetime}, {day} and their
 *    format="…" (ICU) and offset="…" arguments, and the case modifiers
 *    (| uppercase, | lowercase, | trim); {argument …} asks for a value (a
 *    form), {snippet …} nests another snippet: both are skipped and listed.
 * 2. Raycast expands a keyword as soon as it is typed.
 * 3. A snippet without a keyword is pasted from Raycast's list only: it has no
 *    trigger and is listed.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('raycast', (body, ctx) => {
	// Looked up by what the file says: no name an object inherits may answer.
	const MODIFIERS = {
		__proto__: null,
		uppercase: 'upper',
		lowercase: 'lower',
		trim: 'trim',
		'percent-encode': 'urlencode'
	};
	const UNITS = { m: 'min', h: 'h', d: 'd', w: 'w', M: 'm', y: 'y' };
	const pattern = /\{([\w-]+)((?:\s+\w+\s*=\s*(?:"[^"]*"|[^\s"|}]+))*)\s*((?:\|\s*[\w-]+\s*)*)\}/g;
	const argumentsOf = (text) => {
		const result = {};
		for (const match of text.matchAll(/(\w+)\s*=\s*(?:"([^"]*)"|([^\s"|}]+))/g))
			result[match[1]] = match[2] === undefined ? match[3] : match[2];
		return result;
	};

	/** {date}, {time}, {datetime} and {day}, with their offset and format. */
	const date = (name, args, piped, builder) => {
		const offset = /^([+-]\d+)([mhdwMy])$/.exec(args.offset || '');
		if (args.offset && !offset) return ctx.SKIP.UNSUPPORTED_VARIABLE;
		const prefix = offset ? `${offset[1]}${UNITS[offset[2]]}` : '';
		if (name === 'day') {
			if (prefix) return ctx.SKIP.UNSUPPORTED_VARIABLE;
			builder.variable('weekday');
		} else if (args.format) builder.date(name, args.format, 'icu', prefix);
		else builder.variable(name, prefix || undefined, true);
		return true;
	};
	const piping = (name, args, piped, builder) => Boolean(builder.variable(name + piped));
	const HANDLERS = {
		cursor: (name, args, piped, builder) => Boolean(builder.cursor()),
		argument: () => ctx.SKIP.FORM,
		snippet: () => ctx.SKIP.NESTED_SNIPPET,
		clipboard(name, args, piped, builder) {
			const offset = Number(args.offset || 0);
			if (offset > 0) {
				builder.variable(`clipboard_history:${offset + 1}${piped}`);
				builder.lookalike(ctx.LOOKALIKE.CLIPBOARD_HISTORY);
			} else builder.variable(`clipboard${piped}`);
			return true;
		},
		selection: piping,
		uuid: piping,
		date,
		time: date,
		datetime: date,
		day: date
	};

	return ctx.translate(body, pattern, (found, builder) => {
		const [, name, rawArguments, rawModifiers] = found;
		const filters = rawModifiers
			.split('|')
			.map((part) => part.trim())
			.filter(Boolean)
			.map((part) => MODIFIERS[part]);
		if (filters.some((filter) => !filter) || !Object.prototype.hasOwnProperty.call(HANDLERS, name))
			return ctx.SKIP.UNSUPPORTED_VARIABLE;
		const piped = filters.map((filter) => '|' + filter).join('');
		return HANDLERS[name](name, argumentsOf(rawArguments), piped, builder);
	});
});

HOTSTRING_IMPORT.registerFormat({
	id: 'raycast',

	detect(source) {
		if (source.files.length !== 1 || source.files[0].extension !== 'json') return 0;
		try {
			const rows = JSON.parse(source.files[0].text);
			if (!Array.isArray(rows) || !rows.length) return 0;
			// Most rows have the shape: a broken row must not hide the whole file.
			const shaped = rows.filter(
				(row) =>
					row && typeof row === 'object' && 'name' in row && ('text' in row || 'keyword' in row)
			);
			return shaped.length / rows.length >= 0.6 ? 0.9 : 0;
		} catch (_) {
			return 0;
		}
	},

	parse(source, ctx, collect) {
		let rows;
		try {
			rows = JSON.parse(source.files[0].text);
		} catch (_) {
			collect.warn(ctx.WARN.UNREADABLE_ENTRY, source.files[0].path);
			return;
		}
		rows.forEach((row, index) => {
			const where = `${source.files[0].path}#${index + 1}`;
			if (!row || typeof row.text !== 'string')
				return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
			const translated = ctx.syntax('raycast', row.text);
			collect.item({
				trigger: String(row.keyword || ''),
				builder: translated.builder,
				skip: translated.skip,
				flags: { is_word: false, auto_expand: true },
				label: row.name || '',
				category: [],
				where
			});
		});
	}
});
