// tools/lib/text/name-tokens.cjs

/**
 * ==============================================================================
 * MODULE: Name Tokens
 * DESCRIPTION:
 * Tells what one occurrence of a folder name is in a line of any tracked file:
 * a path segment, a whole quoted literal, a placeholder, a name in a regular
 * expression alternation, a word of a comment or of prose, a word inside a
 * string, or a code identifier. A scripted rename (rename-folder.cjs)
 * renames every kind but the last.
 *
 * FEATURES & RATIONALE:
 * 1. Line-local: no parser per language, so it reads Lua, AutoHotkey, shell,
 *    JavaScript, Swift, Python and Markdown alike; a comment opener inside a
 *    string literal opens nothing.
 * ==============================================================================
 */

'use strict';

const QUOTES = new Set(["'", '"', '`']);
const SEPARATORS = new Set(['/', '\\']);
/** A separator class of a regular expression, `[\\/]`, alone or captured. */
const CLASS_BEFORE = /\[[\\/]+\]\)?$/;
const CLASS_AFTER = /^\(?\[[\\/]+\]/;

/** Line comment openers by file extension; Markdown and plain text are all prose. */
const COMMENT_OPENERS = {
	'.lua': ['--'],
	'.ahk': [';', '/*', '*'],
	'.ahk2': [';', '/*', '*'],
	'.py': ['#'],
	'.sh': ['#'],
	'.bash': ['#'],
	'.toml': ['#'],
	'.yml': ['#'],
	'.yaml': ['#'],
	'.ps1': ['#'],
	'.psm1': ['#'],
	'.rb': ['#'],
	'.js': ['//', '/*', '*'],
	'.cjs': ['//', '/*', '*'],
	'.mjs': ['//', '/*', '*'],
	'.ts': ['//', '/*', '*'],
	'.svelte': ['//', '/*', '*', '<!--'],
	'.swift': ['//', '/*', '*'],
	'.go': ['//', '/*', '*'],
	'.c': ['//', '/*', '*'],
	'.h': ['//', '/*', '*'],
	'.m': ['//', '/*', '*'],
	'.java': ['//', '/*', '*'],
	'.kt': ['//', '/*', '*'],
	'.rs': ['//', '/*', '*'],
	'.css': ['/*', '*'],
	'.html': ['<!--'],
	'.nsi': [';', '#'],
	'.nsh': [';', '#']
};
const PROSE_EXTENSIONS = new Set(['.md', '.txt', '']);

/**
 * Walks a line up to `end`, calling `visit(i)` at every index outside a string
 * literal (escapes honored). `visit` may return a value to stop the walk.
 * @param {string} line
 * @param {number} end
 * @param {(i: number) => *} visit
 * @returns {{quote: string|null, found: *}} The quote open at the end, or what visit found.
 */
function walkCode(line, end, visit) {
	let quote = null;
	for (let i = 0; i < end; i++) {
		const c = line[i];
		if (quote) {
			if (c === '\\') i++;
			else if (c === quote) quote = null;
		} else if (QUOTES.has(c)) quote = c;
		else {
			const found = visit(i);
			if (found !== undefined) return { quote, found };
		}
	}
	return { quote, found: undefined };
}

/**
 * Whether a comment opener starts at an index of a line: a leading `*` only
 * as a block-comment continuation, `;` and `#` only after a blank.
 * @param {string} line
 * @param {number} i
 * @param {string} opener
 * @returns {boolean}
 */
function opensComment(line, i, opener) {
	if (!line.startsWith(opener, i)) return false;
	if (opener === '*') return line.slice(0, i).trim() === '';
	if (opener === ';' || opener === '#') return i === 0 || /\s/.test(line[i - 1]);
	return true;
}

/**
 * Where a line's comment starts, or -1: the first opener of the file's
 * language outside a string literal.
 * @param {string} line
 * @param {string[]} openers
 * @returns {number}
 */
function commentStart(line, openers) {
	const { found } = walkCode(line, line.length, (i) =>
		openers.some((opener) => opensComment(line, i, opener)) ? i : undefined
	);
	return found === undefined ? -1 : found;
}

/**
 * Whether a path separator, or a pattern's class of separators, is beside a token.
 * @param {string} left The line before the token.
 * @param {string} right The line after it.
 * @returns {boolean}
 */
function besideSeparator(left, right) {
	if (SEPARATORS.has(left.at(-1)) || SEPARATORS.has(right[0])) return true;
	return CLASS_BEFORE.test(left) || CLASS_AFTER.test(right);
}

/**
 * The kind a token's two neighbors decide alone, or null.
 * @param {string} left The line before the token.
 * @param {string} right The line after it.
 * @returns {string|null}
 */
function neighborKind(left, right) {
	const before = left.at(-1) ?? '';
	const after = right[0] ?? '';
	if (besideSeparator(left, right)) return 'path';
	if (QUOTES.has(before) && before === after) return 'quoted';
	if (before === '<' && after === '>') return 'placeholder';
	// A folder name among others in a regular expression or a case pattern.
	const opens = before === '|' || before === '(';
	const closes = after === '|' || after === ')';
	if (opens && closes && before + after !== '()') return 'alternation';
	return null;
}

/**
 * Classifies one occurrence of a name in a line.
 * @param {string} line
 * @param {number} index Start of the name in the line.
 * @param {number} length Length of the name.
 * @param {string} ext File extension, lowercased.
 * @returns {'path'|'quoted'|'placeholder'|'alternation'|'prose'|'string'|'identifier'}
 */
function classifyToken(line, index, length, ext) {
	const kind = neighborKind(line.slice(0, index), line.slice(index + length));
	if (kind) return kind;
	if (PROSE_EXTENSIONS.has(ext)) return 'prose';
	const start = COMMENT_OPENERS[ext] ? commentStart(line, COMMENT_OPENERS[ext]) : -1;
	if (start !== -1 && start < index) return 'prose';
	return walkCode(line, index, () => undefined).quote === null ? 'identifier' : 'string';
}

module.exports = { classifyToken };
