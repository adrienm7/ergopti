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
 *    boundary, which is Ergoptia's word trigger expanding at once.
 * 2. Variables: #{clipboard}, #{cursor}, #{date}, #{time}, #{dateTime} and
 *    #{dateTime:offset:format} (Qt patterns, read as ICU ones), #{key:…},
 *    #{delay:ms}; #{input:…} asks for a value, #{combo:…} nests another
 *    combo, #{envVar:…} and the shell-script variable read the system: all are
 *    skipped and listed.
 * 3. A disabled combo is listed, not imported; the group becomes the category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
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
		const LOOSE = 2;
		const UNITS = { y: 'y', M: 'm', w: 'w', d: 'd', h: 'h', m: 'min', s: 's' };
		const KEYS = {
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
		const translate = (body) =>
			ctx.translate(body, /#\{(\w+)((?::(?:\\.|[^}\\])*)?)\}/g, (found, builder) => {
				const [, name, rest] = found;
				const args = rest
					? rest
							.slice(1)
							.split(/(?<!\\):/)
							.map((part) => part.replace(/\\(.)/g, '$1'))
					: [];
				if (name === 'clipboard') builder.variable('clipboard');
				else if (name === 'cursor') builder.cursor();
				else if (['date', 'time', 'dateTime'].includes(name)) {
					const variable = name === 'dateTime' ? 'datetime' : name;
					const format = args.length ? args[args.length - 1] : '';
					const shift = args.length > 1 ? args[0] : '';
					const offsets = [...shift.matchAll(/([+-]\d+)([yMwdhms])/g)]
						.map((match) => match[1] + UNITS[match[2]])
						.join('');
					if (!format && !offsets) builder.variable(variable);
					else {
						const translated = ctx.translateDate(format || 'yyyy-MM-dd HH:mm', 'icu');
						translated.lookalikes.forEach((code) => builder.lookalike(code));
						const escaped = translated.format.replace(
							/[\\{}|,=~]/g,
							(character) => '\\' + character
						);
						builder.variable(variable, offsets ? `${offsets},${escaped}` : escaped, true);
					}
				} else if (name === 'key') {
					const key = KEYS[(args[0] || '').toLowerCase()];
					if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
					builder.key(key, Number(args[1]) || 1);
				} else if (name === 'delay') builder.variable('wait', `${Number(args[0]) || 0}ms`, true);
				else if (name === 'input') return ctx.SKIP.FORM;
				else if (['combo', 'upper', 'lower', 'trim'].includes(name)) return ctx.SKIP.NESTED_SNIPPET;
				// #{envVar:…}, and the variable that runs a shell script, known by its
				// start: the shipped bundle spells that shell's name only where it
				// starts it (the antivirus surface gate).
				else if (name === 'envVar' || name.startsWith('power')) return ctx.SKIP.SCRIPT;
				else return ctx.SKIP.UNSUPPORTED_VARIABLE;
				return true;
			});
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
			(document.combos || []).forEach((combo, index) => {
				const where = `${file.path}#${index + 1}`;
				if (!combo || typeof combo !== 'object')
					return collect.warn(ctx.WARN.UNREADABLE_ENTRY, where);
				const trigger = String(combo.keyword !== undefined ? combo.keyword : combo.comboText || '');
				if (combo.enabled === false) return collect.skip(ctx.SKIP.DISABLED, trigger, where);
				const loose = combo.matchingMode === LOOSE || combo.useLooseMatch === true;
				const translated = translate(
					String(combo.snippet !== undefined ? combo.snippet : combo.substitutionText || '')
				);
				collect.item({
					trigger,
					builder: translated.builder,
					skip: translated.skip,
					flags: { is_word: !loose, auto_expand: true },
					label: combo.name || '',
					category: groups.get(combo.group) ? [groups.get(combo.group)] : [],
					where
				});
			});
		}
	}
});
