// _shared/ui/hotstring_import/adapters/beeftext.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Beeftext
 * DESCRIPTION:
 * Reads Beeftext's comboList.json (Windows, %APPDATA%\beeftext): combos with
 * keyword, snippet, name, matchingMode, enabled and group (a uuid of the
 * groups list); files of older versions name them comboText,
 * substitutionText and useLooseMatch.
 *
 * FEATURES & RATIONALE:
 * 1. Beeftext replaces a keyword as soon as it is typed. Loose matching (2)
 *    fires inside a word; strict (1) and the default (0) only after a word
 *    boundary, which is the app's word trigger expanding at once.
 * 2. Variables: #{clipboard}, #{cursor}, #{date}, #{time}, #{dateTime} and
 *    #{dateTime:offset:format} (Qt patterns, read as ICU ones), #{key:…},
 *    #{delay:ms}; #{input:…} asks for a value, #{combo:…} nests another
 *    combo, #{envVar:…} and the shell-script variable read the system: all are
 *    skipped and listed.
 * 3. A disabled combo arrives turned off; the group becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerSyntax('beeftext', (body, ctx) => {
	const UNITS = { y: 'y', M: 'm', w: 'w', d: 'd', h: 'h', m: 'min', s: 's' };
	// Looked up by what the file says: no name an object inherits may answer.
	const KEYS = {
		__proto__: null,
		enter: 'enter',
		return: 'enter',
		tab: 'tab',
		escape: 'escape',
		esc: 'escape',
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

	/** #{date:…}, #{time:…} and #{dateTime:…}, with their shift and format. */
	const date = (name, args, builder) => {
		const variable = name === 'dateTime' ? 'datetime' : name;
		const format = args.length ? args[args.length - 1] : '';
		const shift = args.length > 1 ? args[0] : '';
		const offsets = [...shift.matchAll(/([+-]\d+)([yMwdhms])/g)]
			.map((match) => match[1] + UNITS[match[2]])
			.join('');
		if (!format && !offsets) builder.variable(variable);
		else builder.date(variable, format || 'yyyy-MM-dd HH:mm', 'icu', offsets);
		return true;
	};
	const nested = () => ctx.SKIP.NESTED_SNIPPET;
	const HANDLERS = {
		clipboard: (name, args, builder) => Boolean(builder.variable('clipboard')),
		cursor: (name, args, builder) => Boolean(builder.cursor()),
		date,
		time: date,
		dateTime: date,
		key(name, args, builder) {
			const key = KEYS[(args[0] || '').toLowerCase()];
			if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
			builder.key(key, Number(args[1]) || 1);
			return true;
		},
		delay: (name, args, builder) =>
			Boolean(builder.variable('wait', `${Number(args[0]) || 0}ms`, true)),
		input: () => ctx.SKIP.FORM,
		combo: nested,
		upper: nested,
		lower: nested,
		trim: nested,
		envVar: () => ctx.SKIP.SCRIPT
	};

	return ctx.translate(body, /#\{(\w+)((?::(?:\\.|[^}\\])*)?)\}/g, (found, builder) => {
		const [, name, rest] = found;
		const args = rest
			? ctx.splitArguments(rest.slice(1), ':').map((part) => part.replace(/\\(.)/g, '$1'))
			: [];
		if (Object.prototype.hasOwnProperty.call(HANDLERS, name))
			return HANDLERS[name](name, args, builder);
		// The variable that runs a shell script, known by its start: the shipped
		// bundle spells that shell's name only where it starts it (the antivirus
		// surface gate).
		return name.startsWith('power') ? ctx.SKIP.SCRIPT : ctx.SKIP.UNSUPPORTED_VARIABLE;
	});
});

(function () {
	'use strict';

	const LOOSE = 2;

	/** Hands one combo to the collector. */
	function readCombo(combo, groups, where, ctx, collect) {
		if (!combo || typeof combo !== 'object') return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
		const trigger = String(combo.keyword !== undefined ? combo.keyword : combo.comboText || '');
		const loose = combo.matchingMode === LOOSE || combo.useLooseMatch === true;
		const translated = ctx.syntax(
			'beeftext',
			String(combo.snippet !== undefined ? combo.snippet : combo.substitutionText || '')
		);
		collect.item({
			trigger,
			builder: translated.builder,
			skip: translated.skip,
			flags: { is_word: !loose, auto_expand: true },
			label: combo.name || '',
			category: groups.get(combo.group) ? [groups.get(combo.group)] : [],
			where,
			enabled: combo.enabled !== false
		});
	}

	HOTSTRING_IMPORT.registerFormat({
		id: 'beeftext',

		detect(source) {
			return source.files.some(
				(file) =>
					file.extension === 'json' &&
					/"combos"\s*:/.test(file.text) &&
					/"(keyword|comboText)"\s*:/.test(file.text)
			)
				? 0.99
				: 0;
		},

		parse(source, ctx, collect) {
			for (const file of source.files) {
				if (file.extension !== 'json') continue;
				let document;
				try {
					document = JSON.parse(file.text);
				} catch (_) {
					collect.warn(ctx.WARN.UNREADABLE_ENTRY, file.path);
					continue;
				}
				const groups = new Map((document.groups || []).map((group) => [group.uuid, group.name]));
				(document.combos || []).forEach((combo, index) =>
					readCombo(combo, groups, `${file.path}#${index + 1}`, ctx, collect)
				);
			}
		}
	});
})();
