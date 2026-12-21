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
 *    typed trigger), K, P, S and Z have no Ergoptia twin and are flagged; X
 *    and a hotstring followed by code run a script and are skipped.
 * 2. Send syntax: {Enter}, {Tab}, {Left 3}… become Ergoptia key tokens,
 *    {U+00E9} its character, ^ ! + # with a key a {key:…} chord, `n and `t a
 *    line break and a tab; in R or T mode everything is literal text.
 * 3. Hotkeys and remaps are not hotstrings: the shortcut importer reads them.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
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
		const SEND_KEYS = {
			enter: 'enter',
			return: 'enter',
			tab: 'tab',
			esc: 'escape',
			escape: 'escape',
			bs: 'backspace',
			backspace: 'backspace',
			del: 'delete',
			delete: 'delete',
			ins: 'insert',
			insert: 'insert',
			space: 'space',
			up: 'up',
			down: 'down',
			left: 'left',
			right: 'right',
			home: 'home',
			end: 'end',
			pgup: 'page_up',
			pgdn: 'page_down'
		};
		const MODIFIERS = { '^': 'ctrl', '!': 'alt', '+': 'shift', '#': 'super' };
		const LITERAL_BRACES = { '{': '{', '}': '}', '!': '!', '^': '^', '+': '+', '#': '#' };
		const ESCAPES = {
			n: '\n',
			t: '\t',
			r: '',
			'`': '`',
			';': ';',
			'%': '%',
			':': ':',
			'{': '{',
			'}': '}',
			'"': '"',
			"'": "'"
		};

		const unescape = (text) =>
			text.replace(/`(.)/g, (whole, character) =>
				ESCAPES[character] === undefined ? whole : ESCAPES[character]
			);

		/** Translates a replacement in AutoHotkey's Send syntax. */
		const translateSend = (text) =>
			ctx.translate(
				unescape(text),
				/\{([^{}]+|[{}])\}|([\^!+#]+)(\{[^{}]+\}|.)/g,
				(found, builder) => {
					if (found[2]) {
						const inner = found[3].startsWith('{')
							? found[3].slice(1, -1).toLowerCase()
							: found[3].toLowerCase();
						const key =
							SEND_KEYS[inner] ||
							(/^[a-z0-9]$/.test(inner) || /^f\d{1,2}$/.test(inner) ? inner : null);
						if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
						builder.chord([...found[2]].map((mark) => MODIFIERS[mark]).join('+') + '+' + key);
						return true;
					}
					const body = found[1];
					if (LITERAL_BRACES[body]) {
						builder.text(LITERAL_BRACES[body]);
						return true;
					}
					const unicode = /^U\+([0-9A-Fa-f]{2,6})$/.exec(body);
					if (unicode) {
						builder.text(String.fromCodePoint(parseInt(unicode[1], 16)));
						return true;
					}
					const repeated = /^(\w+)(?:\s+(\d+))?$/.exec(body);
					const key = repeated && SEND_KEYS[repeated[1].toLowerCase()];
					if (key) {
						builder.key(key, repeated[2] ? Number(repeated[2]) : 1);
						return true;
					}
					return ctx.SKIP.UNSUPPORTED_VARIABLE;
				}
			);

		const optionsOf = (text, defaults) => {
			const options = Object.assign({}, defaults);
			for (const match of text.matchAll(/([*?BCKOPRSTXZ])(\d*)|S[IPE]/gi)) {
				const letter = match[1] ? match[1].toUpperCase() : 'S';
				const off = match[2] === '0';
				if (letter === '*') options.auto = !off;
				else if (letter === '?') options.inside = !off;
				else if (letter === 'C') options.caseSensitive = match[2] === '';
				else if (letter === 'R' || letter === 'T') options.raw = !off;
				else if (letter === 'X') options.execute = !off;
				else if (
					letter === 'O' ||
					(letter === 'B' && off) ||
					letter === 'K' ||
					letter === 'P' ||
					letter === 'Z'
				)
					options.ignored = true;
			}
			return options;
		};

		for (const file of source.files) {
			if (!['ahk', 'ah2', 'txt'].includes(file.extension)) continue;
			const lines = file.text.split(/\r?\n/);
			let defaults = {
				auto: false,
				inside: false,
				caseSensitive: false,
				raw: false,
				execute: false,
				ignored: false
			};
			let inComment = false;
			for (let index = 0; index < lines.length; index++) {
				const line = lines[index];
				const where = `${file.path}:${index + 1}`;
				if (/^\s*\/\*/.test(line)) inComment = true;
				if (inComment) {
					if (/\*\/\s*$/.test(line)) inComment = false;
					continue;
				}
				const directive = /^\s*#Hotstring\s+(.*)$/i.exec(line);
				if (directive) {
					if (!/^(EndChars|NoMouse)\b/i.test(directive[1]))
						defaults = optionsOf(directive[1], defaults);
					continue;
				}
				const call = /^\s*Hotstring\(\s*"(:[^:"]*:)([^"]+)"\s*,\s*"((?:[^"`]|`.)*)"\s*\)/i.exec(
					line
				);
				const hotstring = call ? null : /^\s*:([^:\n]*):(.+?)::(.*)$/.exec(line);
				if (!call && !hotstring) continue;
				const options = optionsOf(call ? call[1].slice(1, -1) : hotstring[1], defaults);
				const trigger = unescape(call ? call[2] : hotstring[2]);
				let body = call ? call[3] : hotstring[3];
				if (!call) {
					// A comment needs a space before its semicolon, as AutoHotkey reads it.
					body = body.replace(/\s+;.*$/, '');
					if (body.trim() === '' || /^\s*\{\s*$/.test(body)) {
						const next = lines[index + 1];
						if (next !== undefined && /^\s*\(/.test(next)) {
							const block = [];
							let end = index + 2;
							while (end < lines.length && !/^\s*\)/.test(lines[end])) block.push(lines[end++]);
							if (end >= lines.length) {
								collect.warn(ctx.WARN.UNREADABLE_LINE, where);
								index = end;
								continue;
							}
							body = block.join('\n');
							index = end;
						} else {
							collect.skip(ctx.SKIP.SCRIPT, trigger, where);
							continue;
						}
					}
				}
				if (options.execute) {
					collect.skip(ctx.SKIP.SCRIPT, trigger, where);
					continue;
				}
				let raw = options.raw;
				if (/^\{Raw\}/i.test(body)) {
					raw = true;
					body = body.replace(/^\{Raw\}/i, '');
				}
				if (/^\{Text\}/i.test(body)) {
					raw = true;
					body = body.replace(/^\{Text\}/i, '');
				}
				const translated = raw
					? { builder: ctx.output().text(unescape(body)), skip: null }
					: translateSend(body);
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
});
