// _shared/ui/hotstring_import/adapters/parts/autohotkey_script.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — AutoHotkey Hotstrings of a Script
 * DESCRIPTION:
 * Finds the hotstrings of a script: the `:options:trigger::text` lines, the
 * Hotstring() calls and the ( … ) blocks, with the options a #Hotstring
 * directive sets for the lines below it.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const DEFAULTS = {
		auto: false,
		inside: false,
		caseSensitive: false,
		raw: false,
		execute: false,
		ignored: false
	};
	const SWITCHES = { '*': 'auto', '?': 'inside', R: 'raw', T: 'raw', X: 'execute' };
	// Options that change nothing the app can reproduce.
	const IGNORED = ['O', 'K', 'P', 'Z'];

	const optionsOf = (text, defaults) => {
		const options = Object.assign({}, defaults);
		// The send modes are tried first: the P of SP is not the priority option.
		for (const match of text.matchAll(/S[IPE]|([*?BCKOPRSTXZ])(\d*)/gi)) {
			const letter = match[1] ? match[1].toUpperCase() : 'S';
			const off = match[2] === '0';
			if (SWITCHES[letter]) options[SWITCHES[letter]] = !off;
			else if (letter === 'C') options.caseSensitive = match[2] === '';
			else if (IGNORED.includes(letter) || (letter === 'B' && off)) options.ignored = true;
		}
		return options;
	};

	/** The text of a hotstring line: { text, end }, text null for a script, or { broken, end }. */
	function bodyAt(lines, index, written) {
		// A comment needs a space before its semicolon, as AutoHotkey reads it.
		const body = written.replace(/\s+;.*$/, '');
		if (body.trim() !== '' && !/^\s*\{\s*$/.test(body)) return { text: body, end: index };
		const next = lines[index + 1];
		if (next === undefined || !/^\s*\(/.test(next)) return { text: null, end: index };
		const block = [];
		let end = index + 2;
		while (end < lines.length && !/^\s*\)/.test(lines[end])) block.push(lines[end++]);
		return end < lines.length ? { text: block.join('\n'), end } : { broken: true, end };
	}

	/**
	 * The hotstrings of a script, in order.
	 * @param {string} text - The script.
	 * @yields {{line: number, options: Object, trigger: string, text: ?string, broken: ?boolean}}
	 */
	function* autohotkeyHotstrings(text) {
		const lines = text.split(/\r?\n/);
		const unescape = parts.autohotkeyUnescape;
		let defaults = DEFAULTS;
		let inComment = false;
		for (let index = 0; index < lines.length; index++) {
			const line = lines[index];
			if (/^\s*\/\*/.test(line)) inComment = true;
			if (inComment) {
				inComment = !/\*\/\s*$/.test(line);
				continue;
			}
			const directive = /^\s*#Hotstring\s+(.*)$/i.exec(line);
			if (directive) {
				if (!/^(EndChars|NoMouse)\b/i.test(directive[1]))
					defaults = optionsOf(directive[1], defaults);
				continue;
			}
			const call = /^\s*Hotstring\(\s*":([^:"]*):([^"]+)"\s*,\s*"((?:[^"`]|`.)*)"\s*\)/i.exec(line);
			const found = call || /^\s*:([^:\n]*):(.+?)::(.*)$/.exec(line);
			if (!found) continue;
			const body = call ? { text: call[3], end: index } : bodyAt(lines, index, found[3]);
			const options = optionsOf(found[1], defaults);
			yield { line: index + 1, options, trigger: unescape(found[2]), ...body };
			index = body.end;
		}
	}

	Object.assign(parts, { autohotkeyHotstrings });
})(HOTSTRING_IMPORT_PARTS);
