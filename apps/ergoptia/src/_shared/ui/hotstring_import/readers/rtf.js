// _shared/ui/hotstring_import/readers/rtf.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — RTF to Text
 * DESCRIPTION:
 * Flattens an RTF body to its plain text (TextExpander and aText rich
 * snippets).
 *
 * FEATURES & RATIONALE:
 * 1. macOS writes a line break as a backslash at the end of the line.
 * 2. \ucN says how many fallback characters follow each \uN, group by group.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	// Groups that hold no typed text: their whole content is skipped.
	const SILENT_GROUPS = ['fonttbl', 'colortbl', 'stylesheet', 'info', 'expandedcolortbl', 'pict'];
	// The words and marks that stand for one typed character.
	const WORD_TEXT = {
		par: '\n',
		line: '\n',
		tab: '\t',
		emdash: '\u2014',
		endash: '\u2013',
		bullet: '\u2022',
		lquote: '\u2018',
		rquote: '\u2019',
		ldblquote: '\u201c',
		rdblquote: '\u201d'
	};
	// A nonbreaking space, an optional hyphen (never typed), a nonbreaking hyphen
	// and the two spellings of a paragraph break.
	const SYMBOL_TEXT = { '~': '\u00a0', '-': '', _: '\u2011', '\n': '\n', '\r': '\n' };
	const CONTROL = /^\\([a-z]+)(-?\d+)? ?|^\\'([0-9a-f]{2})|^\\([^a-z])/i;

	// One fallback character: a written byte or a plain character.
	const FALLBACK = /^(?:\\'[0-9a-f]{2}|[^\\{}])/i;

	/**
	 * What one control writes.
	 * @param {RegExpExecArray} control - The match of CONTROL.
	 * @returns {{text: string, silent: boolean, fallback: boolean}} Its text, whether
	 *   it silences the group it opens, and whether fallback characters follow it.
	 */
	function readControl([, word, number, byte, symbol]) {
		const written = (text) => ({ text, silent: false, fallback: false });
		if (byte)
			return written(new TextDecoder('windows-1252').decode(new Uint8Array([parseInt(byte, 16)])));
		if (symbol === '*') return { text: '', silent: true, fallback: false };
		if (symbol)
			return written(
				Object.prototype.hasOwnProperty.call(SYMBOL_TEXT, symbol) ? SYMBOL_TEXT[symbol] : symbol
			);
		if (word === 'u')
			return {
				text: String.fromCharCode((Number(number) + 65536) % 65536),
				silent: false,
				fallback: true
			};
		if (Object.prototype.hasOwnProperty.call(WORD_TEXT, word)) return written(WORD_TEXT[word]);
		return { text: '', silent: SILENT_GROUPS.includes(word), fallback: false };
	}

	/** The index of the last character of the fallback that starts after an index. */
	function skipFallback(rtf, index, count) {
		let last = index;
		while (count > 0) {
			const next = rtf.slice(last + 1);
			// A line break of the file is no character of the text.
			if (next[0] === '\n' || next[0] === '\r') {
				last++;
				continue;
			}
			const fallback = FALLBACK.exec(next);
			if (!fallback) break;
			last += fallback[0].length;
			count--;
		}
		return last;
	}

	/**
	 * Flattens an RTF body to its plain text (TextExpander and aText rich snippets).
	 * @param {string} rtf - The RTF.
	 * @returns {string} The text.
	 */
	function rtfToText(rtf) {
		let out = '';
		// The fallback length of each open group, the body's own first.
		const fallbacks = [1];
		// The depths of the silenced groups the reader is in.
		const silenced = [];
		for (let index = 0; index < rtf.length; index++) {
			const character = rtf[index];
			const depth = fallbacks.length - 1;
			if (character === '{') fallbacks.push(fallbacks[depth]);
			else if (character === '}') {
				if (silenced[silenced.length - 1] === depth) silenced.pop();
				if (depth) fallbacks.pop();
			} else if (character === '\\') {
				const control = CONTROL.exec(rtf.slice(index));
				if (!control) continue;
				index += control[0].length - 1;
				if (silenced.length) continue;
				if (control[1] === 'uc') {
					fallbacks[depth] = Number(control[2]);
					continue;
				}
				const read = readControl(control);
				out += read.text;
				if (read.silent) silenced.push(depth);
				if (read.fallback) index = skipFallback(rtf, index, fallbacks[depth]);
			} else if (!silenced.length && character !== '\n' && character !== '\r') out += character;
		}
		return out.replace(/\n+$/, '');
	}

	Object.assign(parts, { rtfToText });
})(HOTSTRING_IMPORT_PARTS);
