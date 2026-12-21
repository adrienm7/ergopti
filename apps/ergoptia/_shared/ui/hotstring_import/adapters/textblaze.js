// _shared/ui/hotstring_import/adapters/textblaze.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Text Blaze
 * DESCRIPTION:
 * Reads Text Blaze snippets: the JSON file of Dashboard > Import/Export >
 * Export (its folders' snippets, each with a shortcut, a name and a text)
 * or a table with shortcut, snippet and name columns.
 *
 * FEATURES & RATIONALE:
 * 1. Commands: {clipboard}, {cursor}, {key: enter} and the other keys, and
 *    {time: FORMAT; shift=…} with its Moment.js format and its offset; the
 *    form commands ({formtext}, {formmenu}…) ask for a value, {import: …}
 *    nests a snippet, {=…} and {if…} compute: skipped and listed.
 * 2. The export's field names are not published: the reader takes any array
 *    of objects that carry a shortcut and a text, and the folder name each
 *    sits under, and lists the rest as unreadable.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'textblaze',

	detect(source) {
		return source.files.some(
			(file) =>
				/\{(formtext|formmenu|time|import)\s*:/.test(file.text) || /"shortcut"\s*:/.test(file.text)
		)
			? 0.7
			: 0;
	},

	parse(source, ctx, collect) {
		const KEYS = {
			enter: 'enter',
			tab: 'tab',
			esc: 'escape',
			escape: 'escape',
			left: 'left',
			right: 'right',
			up: 'up',
			down: 'down',
			home: 'home',
			end: 'end',
			backspace: 'backspace',
			delete: 'delete',
			space: 'space'
		};
		const UNITS = { s: 's', m: 'min', h: 'h', D: 'd', W: 'w', M: 'm', Y: 'y' };
		const translate = (body) =>
			ctx.translate(
				body,
				/\{=[^{}]*\}|\{([\w-]+)\s*(?::((?:\\.|[^{}\\])*))?\}/g,
				(found, builder) => {
					const [whole, name, rest] = found;
					if (whole.startsWith('{=')) return ctx.SKIP.SCRIPT;
					const parts = (rest || '').split(/(?<!\\);/).map((part) => part.trim());
					const settings = Object.fromEntries(
						parts.slice(1).map((part) => part.split('=').map((side) => side.trim()))
					);
					if (name === 'clipboard') builder.variable('clipboard');
					else if (name === 'cursor') builder.cursor();
					else if (name === 'key') {
						const key = KEYS[(parts[0] || '').toLowerCase()];
						if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						builder.key(key);
					} else if (name === 'time') {
						const shift = /^([+-]\d+)([smhDWMY])$/.exec(settings.shift || '');
						if (settings.shift && !shift) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						const translated = ctx.translateDate(parts[0] || 'YYYY-MM-DD', 'moment');
						translated.lookalikes.forEach((code) => builder.lookalike(code));
						const format = translated.format.replace(
							/[\\{}|,=~]/g,
							(character) => '\\' + character
						);
						builder.variable(
							'datetime',
							shift ? `${shift[1]}${UNITS[shift[2]]},${format}` : format,
							true
						);
					} else if (name.startsWith('form')) return ctx.SKIP.FORM;
					else if (name === 'import') return ctx.SKIP.NESTED_SNIPPET;
					else return ctx.SKIP.UNSUPPORTED_VARIABLE;
					return true;
				}
			);
		for (const file of source.files) {
			if (file.extension !== 'json') {
				ctx.readTable(file, collect, {
					headers: {
						trigger: ['shortcut'],
						output: ['snippet', 'text'],
						label: ['name'],
						category: ['folder']
					},
					positional: ['trigger', 'output', 'label'],
					translate,
					category: []
				});
				continue;
			}
			let document;
			try {
				document = JSON.parse(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			let index = 0;
			const visit = (value, folder) => {
				if (Array.isArray(value)) return value.forEach((child) => visit(child, folder));
				if (!value || typeof value !== 'object') return;
				const text =
					typeof value.text === 'string'
						? value.text
						: typeof value.content === 'string'
							? value.content
							: null;
				if (typeof value.shortcut === 'string' && text !== null) {
					index++;
					const translated = translate(text);
					collect.item({
						trigger: value.shortcut,
						builder: translated.builder,
						skip: translated.skip,
						label: value.name || '',
						category: folder ? [folder] : [],
						where: `${file.path}#${index}`
					});
					return;
				}
				const name = typeof value.name === 'string' && !('shortcut' in value) ? value.name : folder;
				for (const child of Object.values(value))
					if (child && typeof child === 'object') visit(child, name);
			};
			visit(document, '');
		}
	}
});
