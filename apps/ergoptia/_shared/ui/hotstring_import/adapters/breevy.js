// _shared/ui/hotstring_import/adapters/breevy.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Breevy
 * DESCRIPTION:
 * Reads a Breevy library (Windows, .bvy XML): folders <f n="…"> holding text
 * abbreviations <a a="abbr1|abbr2" e="expansion" d="description" c t>; the
 * program <p> and web page <w> entries are listed, not imported.
 *
 * FEATURES & RATIONALE:
 * 1. Timing: t=3 expands at once, t=5 after a word-ending character; t=4
 *    waits for Breevy's trigger key, which Ergoptia has not, and is flagged.
 *    c=0 matches the case exactly.
 * 2. Macros: %(clipboard), %(cursor), %(Key …) with a repeat, the date parts
 *    %(Day) %(Month) %(Year) %(WeekdayName) %(MonthName) %(#Hour) %(Minute)
 *    %(Second); %(Input …) asks for a value and %(Abbreviation …) nests one:
 *    both are skipped and listed. Breevy's own %(B), %(I), %(U) formatting
 *    marks are dropped, the text kept.
 * 3. The folder path becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'breevy',

	detect(source) {
		return source.files.some((file) => /<Breevy\b/.test(file.text)) ? 0.99 : 0;
	},

	parse(source, ctx, collect) {
		const IMMEDIATE = '3';
		const TRIGGER_KEY = '4';
		const CASE_EXACT = '0';
		const DATE_PARTS = {
			day: 'DD',
			month: 'MM',
			year: 'YYYY',
			weekdayname: 'dddd',
			monthname: 'MMMM',
			'#hour': 'HH',
			hour: 'HH',
			minute: 'mm',
			second: 'ss'
		};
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
			del: 'delete',
			space: 'space'
		};
		const translate = (body) =>
			ctx.translate(body, /%\(([^()]*)\)/g, (found, builder) => {
				const inner = found[1].trim();
				const lower = inner.toLowerCase();
				if (lower === 'clipboard') builder.variable('clipboard');
				else if (lower === 'cursor') builder.cursor();
				else if (DATE_PARTS[lower]) builder.variable('date', DATE_PARTS[lower], true);
				else if (['b', 'i', 'u', '/b', '/i', '/u'].includes(lower))
					builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
				else if (lower.startsWith('input ')) return ctx.SKIP.FORM;
				else if (lower.startsWith('abbreviation ')) return ctx.SKIP.NESTED_SNIPPET;
				else if (lower.startsWith('key ')) {
					const [chord, count] = inner.slice(4).trim().split(/\s+/);
					const parts = chord.toLowerCase().split('+');
					const key =
						KEYS[parts[parts.length - 1]] ||
						(/^[a-z0-9]$/.test(parts[parts.length - 1]) ? parts[parts.length - 1] : null);
					if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
					if (parts.length === 1) builder.key(key, Number(count) || 1);
					else
						builder.chord(
							parts
								.slice(0, -1)
								.map((part) => (part === 'win' ? 'super' : part))
								.join('+') +
								'+' +
								key +
								(Number(count) > 1 ? '*' + Number(count) : '')
						);
				} else return ctx.SKIP.UNSUPPORTED_VARIABLE;
				return true;
			});
		const attribute = (element, name) => {
			const match = new RegExp(`\\s${name}="([^"]*)"`).exec(element);
			return match === null
				? null
				: ctx.htmlToText(match[1].replace(/&#10;/g, '\n').replace(/&#13;/g, ''));
		};
		for (const file of source.files) {
			if (!/<Breevy\b/.test(file.text)) continue;
			const folders = [];
			let index = 0;
			for (const tag of file.text.matchAll(/<(\/?)([fapw])\b([^>]*?)(\/?)>/g)) {
				const [, closing, kind, attributes, selfClosing] = tag;
				if (kind === 'f') {
					if (closing) folders.pop();
					else if (!selfClosing) folders.push(attribute(' ' + attributes, 'n') || '');
					continue;
				}
				if (closing) continue;
				index++;
				const where = `${file.path}#${index}`;
				const triggers = (attribute(' ' + attributes, 'a') || '').split('|').filter(Boolean);
				if (kind !== 'a') {
					collect.skip(ctx.SKIP.UNSUPPORTED_KIND, triggers[0] || '', where);
					continue;
				}
				const expansion = attribute(' ' + attributes, 'e');
				if (expansion === null) {
					collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
					continue;
				}
				const timing = attribute(' ' + attributes, 't');
				const translated = translate(expansion);
				if (timing === TRIGGER_KEY) translated.builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
				if (!triggers.length)
					collect.skip(ctx.SKIP.NO_TRIGGER, attribute(' ' + attributes, 'd') || '', where);
				for (const trigger of triggers)
					collect.item({
						trigger,
						builder: translated.builder,
						skip: translated.skip,
						flags: {
							auto_expand: timing === IMMEDIATE,
							is_case_sensitive: attribute(' ' + attributes, 'c') === CASE_EXACT
						},
						label: attribute(' ' + attributes, 'd') || '',
						category: folders.filter((name) => name && !/^All Abbreviations/.test(name)),
						where
					});
			}
		}
	}
});
