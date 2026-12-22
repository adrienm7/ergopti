// _shared/ui/hotstring_import/readers/dates.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Date Formats
 * DESCRIPTION:
 * Translates a date pattern of another tool to an Ergoptia date format.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The quotes that keep text literal in each dialect. */
	const LITERAL_QUOTES = { icu: ["'", "'"], moment: ['[', ']'] };

	/** The literal text quoted at an index, or null when none starts there. */
	function quotedLiteral(pattern, index, dialect) {
		const quotes = LITERAL_QUOTES[dialect];
		if (!quotes || pattern[index] !== quotes[0]) return null;
		const end = pattern.indexOf(quotes[1], index + 1);
		const text = pattern.slice(index + 1, end < 0 ? pattern.length : end);
		return {
			// ICU writes an apostrophe as two of them.
			text: dialect === 'icu' && text === '' ? "'" : text,
			next: end < 0 ? pattern.length : end + 1
		};
	}

	/** The length of a token with no Ergoptia twin at an index, 0 for a plain character. */
	function unknownTokenLength(character, dialect) {
		if (dialect === 'strftime') return character === '%' ? 2 : 0;
		return /[A-Za-z]/.test(character) ? 1 : 0;
	}

	/**
	 * Translates a date pattern of another tool to an Ergoptia date format.
	 * Letters that are no token are kept as literal text in [brackets]; a token
	 * with no Ergoptia twin is approximated or dropped, and said so.
	 * @param {string} pattern - The source pattern.
	 * @param {string} dialect - 'strftime', 'icu' or 'moment'.
	 * @returns {{format: string, lookalikes: string[]}} The Ergoptia format.
	 */
	function translateDate(pattern, dialect) {
		if (!parts.DATE_DIALECTS[dialect])
			throw new Error(`hotstring import: unknown date dialect ${dialect}`);
		// Longest token first: « dddd » is one token, never « dd » twice.
		const table = parts.DATE_DIALECTS[dialect].slice().sort((a, b) => b[0].length - a[0].length);
		let format = '';
		let literal = '';
		const lookalikes = new Set();
		// Literal text needs brackets only where a letter could read as a token.
		const flush = () => {
			if (literal) format += /[A-Za-z]/.test(literal) ? `[${literal}]` : literal;
			literal = '';
		};
		for (let index = 0; index < pattern.length; ) {
			const quoted = quotedLiteral(pattern, index, dialect);
			if (quoted) {
				literal += quoted.text;
				index = quoted.next;
				continue;
			}
			const match = table.find(([token]) => pattern.startsWith(token, index));
			if (match) {
				flush();
				format += match[1];
				if (match[2]) lookalikes.add(parts.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
				index += match[0].length;
				continue;
			}
			const character = pattern[index];
			const unknown = unknownTokenLength(character, dialect);
			if (unknown) lookalikes.add(parts.LOOKALIKE.DATE_TOKEN_DROPPED);
			else if (character !== '[' && character !== ']') literal += character;
			index += unknown || 1;
		}
		flush();
		return { format, lookalikes: [...lookalikes] };
	}

	Object.assign(parts, { translateDate });
})(HOTSTRING_IMPORT_PARTS);
