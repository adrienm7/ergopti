// _shared/ui/hotstring_import/adapters/parts/autohotkey_send.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — AutoHotkey Send Syntax
 * DESCRIPTION:
 * What a hotstring types in AutoHotkey's Send syntax: {Enter}, {Left 3}, ^c,
 * {U+20AC} and the literal braces, after its backtick escapes.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT, HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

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

	/** Replaces the backtick escapes of a line. */
	parts.autohotkeyUnescape = (text) =>
		text.replace(/`(.)/g, (whole, character) =>
			ESCAPES[character] === undefined ? whole : ESCAPES[character]
		);
})(HOTSTRING_IMPORT_PARTS);

HOTSTRING_IMPORT.registerSyntax('autohotkey', (body, ctx) => {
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

	/** ^c and !{F4}: a key held with its modifiers. */
	const chord = (builder, marks, pressed) => {
		const inner = (pressed.startsWith('{') ? pressed.slice(1, -1) : pressed).toLowerCase();
		const key = SEND_KEYS[inner] || (/^([a-z0-9]|f\d{1,2})$/.test(inner) ? inner : null);
		if (!key) return ctx.SKIP.UNSUPPORTED_VARIABLE;
		builder.chord([...marks].map((mark) => MODIFIERS[mark]).join('+') + '+' + key);
		return true;
	};

	return ctx.translate(
		HOTSTRING_IMPORT_PARTS.autohotkeyUnescape(body),
		/\{([^{}]+|[{}])\}|([\^!+#]+)(\{[^{}]+\}|.)/g,
		(found, builder) => {
			if (found[2]) return chord(builder, found[2], found[3]);
			const inner = found[1];
			const unicode = /^U\+([0-9A-Fa-f]{2,6})$/.exec(inner);
			const repeated = /^(\w+)(?:\s+(\d+))?$/.exec(inner);
			const key = repeated && SEND_KEYS[repeated[1].toLowerCase()];
			if (LITERAL_BRACES[inner]) builder.text(LITERAL_BRACES[inner]);
			else if (unicode) builder.text(String.fromCodePoint(parseInt(unicode[1], 16)));
			else if (key) builder.key(key, repeated[2] ? Number(repeated[2]) : 1);
			else return ctx.SKIP.UNSUPPORTED_VARIABLE;
			return true;
		}
	);
});
