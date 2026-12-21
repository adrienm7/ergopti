// _shared/ui/hotstring_import/adapters/rockettypist.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Rocket Typist
 * DESCRIPTION:
 * Reads Rocket Typist exports (macOS): a .rtfolder property list (title and a
 * snippets array) or single .rockettypist snippets (title, abbreviation,
 * plainText, executesAsJavaScript).
 *
 * FEATURES & RATIONALE:
 * 1. Macros: %clipboard%, %cursor%, %specialKey:value=…:specialKey%, a
 *    %date:…:date% with its day offset (math=N:mathType=days) and its named
 *    length; %textfield…%, %options…% and the other inputs ask for a value,
 *    %snippet…% nests one: skipped and listed. A JavaScript snippet runs code.
 * 2. The folder title becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'rockettypist',

	detect(source) {
		return source.files.some(
			(file) =>
				['rtfolder', 'rockettypist', 'plist'].includes(file.extension) &&
				/rocket-typist|<key>executesAsJavaScript<\/key>/.test(file.text)
		)
			? 0.99
			: 0;
	},

	parse(source, ctx, collect) {
		const KEYS = {
			tab: 'tab',
			return: 'enter',
			enter: 'enter',
			escape: 'escape',
			left: 'left',
			right: 'right',
			up: 'up',
			down: 'down',
			delete: 'backspace',
			forwarddelete: 'delete',
			space: 'space'
		};
		const DAY_UNITS = { days: 'd', weeks: 'w', months: 'm', years: 'y' };
		const translate = (body) =>
			ctx.translate(body, /%(clipboard|cursor)%|%(\w+)((?::[^%]*)?):\2%/g, (found, builder) => {
				const [, simple, name, rest] = found;
				if (simple === 'clipboard') builder.variable('clipboard');
				else if (simple === 'cursor') builder.cursor();
				else {
					const args = Object.fromEntries(
						(rest || '')
							.slice(1)
							.split(':')
							.filter(Boolean)
							.map((part) => part.split('='))
					);
					if (name === 'specialKey') {
						const key = KEYS[String(args.value || '').toLowerCase()];
						if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						builder.key(key);
					} else if (name === 'date') {
						const amount = Number(args.math || 0);
						const unit = DAY_UNITS[args.mathType || 'days'];
						const variable =
							args.timeLength && args.timeLength !== 'none'
								? args.dateLength === 'none'
									? 'time'
									: 'datetime'
								: 'date';
						builder.lookalike(ctx.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
						if (amount && unit)
							builder.variable(variable, `${amount > 0 ? '+' : ''}${amount}${unit}`, true);
						else builder.variable(variable);
					} else if (name === 'snippet') return ctx.SKIP.NESTED_SNIPPET;
					else if (['textfield', 'options', 'textarea', 'datepicker', 'checkbox'].includes(name))
						return ctx.SKIP.FORM;
					else return ctx.SKIP.UNSUPPORTED_VARIABLE;
				}
				return true;
			});
		const read = (snippet, category, where) => {
			if (!snippet || typeof snippet !== 'object')
				return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
			const trigger = String(snippet.abbreviation || '');
			if (snippet.executesAsJavaScript === true || snippet.executesAsJavaScript === 1)
				return collect.skip(ctx.SKIP.SCRIPT, trigger || snippet.title, where);
			if (snippet.formatted) collect.warn(ctx.WARN.RICH_TEXT_FLATTENED, where);
			const translated = translate(String(snippet.plainText || ''));
			collect.item({
				trigger,
				builder: translated.builder,
				skip: translated.skip,
				label: snippet.title || '',
				category,
				where
			});
		};
		for (const file of source.files) {
			if (!['rtfolder', 'rockettypist', 'plist'].includes(file.extension)) continue;
			let document;
			try {
				document = ctx.parsePlist(file.text);
			} catch (_) {
				collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
				continue;
			}
			if (Array.isArray(document.snippets))
				document.snippets.forEach((snippet, index) =>
					read(snippet, document.title ? [document.title] : [], `${file.path}#${index + 1}`)
				);
			else read(document, [], file.path);
		}
	}
});
