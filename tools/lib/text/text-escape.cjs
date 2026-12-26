// tools/lib/text/text-escape.cjs

/**
 * ==============================================================================
 * MODULE: Text Escapes
 * DESCRIPTION:
 * The escapes tools apply before they splice literal text into a regular
 * expression, a regular-expression literal, a quoted JavaScript string or a
 * Markdown table cell, and the Lua and AutoHotkey literals generators write.
 *
 * FEATURES & RATIONALE:
 * 1. Complete: the escape character itself is escaped with the others, so a
 *    literal ending in a backslash cannot cancel the escape added after it.
 * 2. One spelling: tools import these instead of repeating a partial
 *    `.replace(/\./g, ...)` that covers only the characters seen so far.
 * ==============================================================================
 */

'use strict';

/**
 * Escapes every regular-expression metacharacter of a literal.
 * @param {string} text Literal text.
 * @returns {string} Regular-expression source matching exactly that text.
 */
function escapeRegExp(text) {
	return String(text).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/**
 * Escapes a literal for the source of a regular-expression literal
 * (`/.../`): every metacharacter, plus the slash that would end the literal.
 * @param {string} text Literal text.
 * @returns {string} Source to write between two `/` delimiters.
 */
function escapeRegExpLiteral(text) {
	return String(text).replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
}

/**
 * Escapes text for the inside of a single-quoted JavaScript string literal:
 * the backslash first, then the quote, so no input ends the literal early.
 * @param {string} text Raw text without line breaks.
 * @returns {string} Text to write between two `'` delimiters.
 * @throws {Error} When the text holds a line break, which no such literal holds.
 */
function escapeSingleQuoted(text) {
	const value = String(text);
	if (/[\r\n\u2028\u2029]/.test(value))
		throw new Error(`no line break fits a quoted literal: ${JSON.stringify(value)}`);
	return value.replace(/[\\']/g, '\\$&');
}

/**
 * Escapes a Markdown table cell and folds its line breaks. A GFM table row
 * reads `\x` as one escaped pair, so only a pipe and the backslashes right
 * before it can end a cell early: each such backslash is doubled and the pipe
 * escaped. Other backslashes stay as written, because a code span such as
 * `C:\Windows` shows a doubled backslash literally.
 * @param {string} text Cell text.
 * @returns {string} Text safe to place between two `|` delimiters.
 */
function escapeTableCell(text) {
	return String(text)
		.replace(/\\*\|/g, (run) => `${'\\'.repeat(2 * (run.length - 1))}\\|`)
		.replace(/\r?\n/g, ' ');
}

/**
 * Rewrites the \uXXXX escapes of a JSON spelling. An escaped backslash is
 * consumed first, so the text `\u0041` after one is not taken for an escape.
 * @param {string} json Output of JSON.stringify for one string.
 * @param {(hex: string) => string} write Spells one escaped code.
 * @returns {string} The rewritten spelling.
 */
function rewriteJsonUnicodeEscapes(json, write) {
	return json.replace(/\\\\|\\u([0-9a-f]{4})/gi, (match, hex) =>
		hex === undefined ? match : write(hex)
	);
}

/**
 * Writes text as a Lua string literal.
 * @param {string} text Raw text.
 * @returns {string} The quoted literal.
 */
function quoteLua(text) {
	// JSON's \uXXXX is no Lua escape: a low code is a byte, the rest stays text.
	return rewriteJsonUnicodeEscapes(JSON.stringify(text), (hex) => {
		const code = parseInt(hex, 16);
		return code < 256 ? `\\${String(code).padStart(3, '0')}` : String.fromCharCode(code);
	});
}

/**
 * Writes text as an AutoHotkey v2 string literal. Its escape character is the
 * backtick and a backslash is literal, so a JSON spelling does not parse.
 * Line breaks and tabs are named; a `;` is escaped so none starts a comment.
 * @param {string} text Raw text.
 * @returns {string} The quoted literal.
 */
function quoteAhk(text) {
	const named = { '\t': '`t', '\r': '`r', '\n': '`n' };
	return `"${text.replace(/[`";\t\r\n]/g, (ch) => named[ch] ?? '`' + ch)}"`;
}

module.exports = {
	escapeRegExp,
	escapeRegExpLiteral,
	escapeSingleQuoted,
	escapeTableCell,
	quoteLua,
	rewriteJsonUnicodeEscapes,
	quoteAhk
};
