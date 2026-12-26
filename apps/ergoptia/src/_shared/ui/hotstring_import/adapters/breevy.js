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
 *    waits for Breevy's trigger key, which the app has not, and is flagged.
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
HOTSTRING_IMPORT.registerSyntax('breevy', (body, ctx) => {
	// Looked up by what the file says: no name an object inherits may answer.
	const DATE_PARTS = {
		__proto__: null,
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
		__proto__: null,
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
	// Breevy's name of a modifier whose template name differs.
	const MODIFIERS = { __proto__: null, win: 'super' };
	const MARKUP = ['b', 'i', 'u', '/b', '/i', '/u'];

	/** %(key ctrl+a 2): a key or a chord, repeated. */
	const press = (written, builder) => {
		const [chord, count] = written.trim().split(/\s+/);
		const parts = chord.toLowerCase().split('+');
		const last = parts.pop();
		const key = KEYS[last] || (/^[a-z0-9]$/.test(last) ? last : null);
		if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
		const times = Number(count) || 1;
		const held = parts.map((part) => MODIFIERS[part] || part).join('+');
		if (held) builder.chord(`${held}+${key}${times > 1 ? '*' + times : ''}`);
		else builder.key(key, times);
		return true;
	};

	return ctx.translate(body, /%\(([^()]*)\)/g, (found, builder) => {
		const inner = found[1].trim();
		const lower = inner.toLowerCase();
		if (lower.startsWith('input ')) return ctx.SKIP.FORM;
		if (lower.startsWith('abbreviation ')) return ctx.SKIP.NESTED_SNIPPET;
		if (lower.startsWith('key ')) return press(inner.slice(4), builder);
		if (lower === 'clipboard') builder.variable('clipboard');
		else if (lower === 'cursor') builder.cursor();
		else if (DATE_PARTS[lower]) builder.variable('date', DATE_PARTS[lower], true);
		else if (MARKUP.includes(lower)) builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
		else return ctx.SKIP.UNSUPPORTED_VARIABLE;
		return true;
	});
});

(function () {
	'use strict';

	const IMMEDIATE = '3';
	const TRIGGER_KEY = '4';
	const CASE_EXACT = '0';

	/** Reads one attribute of a tag, or null when it has none. */
	const attribute = (element, name, ctx) => {
		const match = new RegExp(`\\s${name}="([^"]*)"`).exec(element);
		return match === null
			? null
			: ctx.htmlToText(match[1].replace(/&#10;/g, '\n').replace(/&#13;/g, ''));
	};

	/** Hands one <a> element to the collector, filed in the folders open around it. */
	function readAbbreviation(read, triggers, folders, where, ctx, collect) {
		const expansion = read('e');
		if (expansion === null) return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
		const timing = read('t');
		const translated = ctx.syntax('breevy', expansion);
		const label = read('d') || '';
		if (timing === TRIGGER_KEY) translated.builder.lookalike(ctx.LOOKALIKE.OPTION_IGNORED);
		if (!triggers.length) collect.skip(ctx.SKIP.NO_TRIGGER, label, where);
		for (const trigger of triggers)
			collect.item({
				trigger,
				builder: translated.builder,
				skip: translated.skip,
				flags: { auto_expand: timing === IMMEDIATE, is_case_sensitive: read('c') === CASE_EXACT },
				label,
				category: folders.filter((name) => name && !/^All Abbreviations/.test(name)),
				where
			});
	}

	HOTSTRING_IMPORT.registerFormat({
		id: 'breevy',

		detect(source) {
			return source.files.some((file) => /<Breevy\b/.test(file.text)) ? 0.99 : 0;
		},

		parse(source, ctx, collect) {
			for (const file of source.files) {
				if (!/<Breevy\b/.test(file.text)) continue;
				const folders = [];
				let index = 0;
				for (const tag of file.text.matchAll(/<(\/?)([fapw])\b([^>]*?)(\/?)>/g)) {
					const [, closing, kind, attributes, selfClosing] = tag;
					const read = (name) => attribute(' ' + attributes, name, ctx);
					if (kind === 'f') {
						if (closing) folders.pop();
						else if (!selfClosing) folders.push(read('n') || '');
						continue;
					}
					if (closing) continue;
					index++;
					const where = `${file.path}#${index}`;
					const triggers = (read('a') || '').split('|').filter(Boolean);
					if (kind === 'a') readAbbreviation(read, triggers, folders, where, ctx, collect);
					else collect.skip(ctx.SKIP.UNSUPPORTED_KIND, triggers[0] || '', where);
				}
			}
		}
	});
})();
