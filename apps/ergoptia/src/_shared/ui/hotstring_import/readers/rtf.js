// _shared/ui/hotstring_import/readers/rtf.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — RTF to Text
 * DESCRIPTION:
 * Flattens an RTF body to its plain text (TextExpander and aText rich
 * snippets).
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	// Groups that hold no typed text: their whole content is skipped.
	const SILENT_GROUPS = ['fonttbl', 'colortbl', 'stylesheet', 'info', 'expandedcolortbl'];
	const CONTROL = /^\\([a-z]+)(-?\d+)? ?|^\\'([0-9a-f]{2})|^\\([^a-z])/i;

	/**
	 * What one control writes.
	 * @param {RegExpExecArray} control - The match of CONTROL.
	 * @returns {{text: string, silent: boolean, fallback: boolean}} Its text, whether
	 *   it silences the group it opens, and whether a fallback character follows it.
	 */
	function readControl([, word, number, byte, symbol]) {
		const written = (text) => ({ text, silent: false, fallback: false });
		if (byte)
			return written(new TextDecoder('windows-1252').decode(new Uint8Array([parseInt(byte, 16)])));
		if (symbol === '*') return { text: '', silent: true, fallback: false };
		if (symbol) return written(symbol === '\n' || symbol === '\r' ? '' : symbol);
		if (word === 'par' || word === 'line') return written('\n');
		if (word === 'tab') return written('\t');
		if (word === 'u')
			return {
				text: String.fromCharCode((Number(number) + 65536) % 65536),
				silent: false,
				fallback: true
			};
		return { text: '', silent: SILENT_GROUPS.includes(word), fallback: false };
	}

	/**
	 * Flattens an RTF body to its plain text (TextExpander and aText rich snippets).
	 * @param {string} rtf - The RTF.
	 * @returns {string} The text.
	 */
	function rtfToText(rtf) {
		let out = '';
		let depth = 0;
		// The depths of the silenced groups the reader is in.
		const silenced = [];
		for (let index = 0; index < rtf.length; index++) {
			const character = rtf[index];
			if (character === '{') depth++;
			else if (character === '}') {
				if (silenced[silenced.length - 1] === depth) silenced.pop();
				depth--;
			} else if (character === '\\') {
				const control = CONTROL.exec(rtf.slice(index));
				if (!control) continue;
				index += control[0].length - 1;
				if (silenced.length) continue;
				const read = readControl(control);
				out += read.text;
				if (read.silent) silenced.push(depth);
				// \uN is followed by its one-character fallback (\uc1), never typed.
				if (read.fallback && rtf[index + 1] && !'\\{}'.includes(rtf[index + 1])) index++;
			} else if (!silenced.length && character !== '\n' && character !== '\r') out += character;
		}
		return out.replace(/\n+$/, '');
	}

	Object.assign(parts, { rtfToText });
})(HOTSTRING_IMPORT_PARTS);
