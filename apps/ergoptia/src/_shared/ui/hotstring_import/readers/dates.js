// _shared/ui/hotstring_import/readers/dates.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Date Formats
 * DESCRIPTION:
 * Translates a date pattern of another tool to an in-app date format.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The quotes that keep text literal in each dialect. */
	const LITERAL_QUOTES = { icu: ["'", "'"], moment: ['[', ']'] };

	// A strftime specifier with its padding flags, width and precision, so none
	// of its characters is left over as text.
	const STRFTIME_SPECIFIER = /^%(?:[-_0#^]*[.:0-9]*[A-Za-z]|.?)/;
	const STRFTIME_FLAGGED = /^%[-_0#^]+([A-Za-z])/;

	/** The literal text quoted at an index, or null when none starts there. */
	function quotedLiteral(pattern, index, dialect) {
		const quotes = LITERAL_QUOTES[dialect];
		if (!quotes || pattern[index] !== quotes[0]) return null;
		const [open, close] = quotes;
		// ICU writes an apostrophe as two of them, inside a quoted text as outside.
		const doubled = dialect === 'icu';
		if (doubled && pattern[index + 1] === open) return { text: open, next: index + 2 };
		let text = '';
		let end = index + 1;
		for (; end < pattern.length; end++) {
			if (pattern[end] === close) {
				if (!doubled || pattern[end + 1] !== close) break;
				end++;
			}
			text += pattern[end];
		}
		return { text, next: end + 1 };
	}

	/** The length of a token with no in-app twin at an index, 0 for a plain character. */
	function unknownTokenLength(pattern, index, dialect) {
		if (dialect === 'strftime') {
			const specifier = STRFTIME_SPECIFIER.exec(pattern.slice(index));
			return specifier ? specifier[0].length : 0;
		}
		return /[A-Za-z]/.test(pattern[index]) ? 1 : 0;
	}

	/** The token a source pattern writes at an index, with its in-app twin, or null. */
	function tokenAt(table, pattern, index, dialect) {
		const known = table.find(([token]) => pattern.startsWith(token, index));
		if (known) return { length: known[0].length, twin: known[1], approximated: !!known[2] };
		const flagged = dialect === 'strftime' && STRFTIME_FLAGGED.exec(pattern.slice(index));
		const padded = flagged && table.find(([token]) => token === `%${flagged[1]}`);
		if (!padded) return null;
		// Zero padding is what the twin writes; another flag is only close to it.
		const approximated = !!padded[2] || !/^%0+[A-Za-z]$/.test(flagged[0]);
		return { length: flagged[0].length, twin: padded[1], approximated };
	}

	/**
	 * Translates a date pattern of another tool to an in-app date format.
	 * Letters that are no token are kept as literal text in [brackets]; a token
	 * with no in-app twin is approximated or dropped, and said so.
	 * @param {string} pattern - The source pattern.
	 * @param {string} dialect - 'strftime', 'icu' or 'moment'.
	 * @returns {{format: string, lookalikes: string[]}} The in-app format.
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
			const match = tokenAt(table, pattern, index, dialect);
			if (match) {
				flush();
				format += match.twin;
				if (match.approximated) lookalikes.add(parts.LOOKALIKE.DATE_TOKEN_APPROXIMATED);
				index += match.length;
				continue;
			}
			const character = pattern[index];
			const unknown = unknownTokenLength(pattern, index, dialect);
			if (unknown) lookalikes.add(parts.LOOKALIKE.DATE_TOKEN_DROPPED);
			else if (character !== '[' && character !== ']') literal += character;
			index += unknown || 1;
		}
		flush();
		return { format, lookalikes: [...lookalikes] };
	}

	Object.assign(parts, { translateDate });
})(HOTSTRING_IMPORT_PARTS);
