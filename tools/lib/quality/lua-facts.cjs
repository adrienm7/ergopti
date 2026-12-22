// tools/lib/quality/lua-facts.cjs

/**
 * ==============================================================================
 * MODULE: Lua Facts
 * DESCRIPTION:
 * Tokenizes one Lua file and returns what the code quality ratchet measures:
 * its functions (length and McCabe complexity), the fields its module table
 * exports, the modules it requires and its token stream for the clone index.
 *
 * FEATURES & RATIONALE:
 * 1. No maintained Lua parser ships for Node, and none is needed: once
 *    comments and strings (long brackets included) are consumed, Lua's block
 *    keywords are unambiguous. `function`, `if`, `do` and `repeat` open a
 *    block; `end` and `until` close one. `for` and `while` open theirs through
 *    `do`.
 * 2. A field named like a keyword (`t.end`, `obj:if`) is not a keyword.
 * 3. The module table is the name of the file's last `return <name>`; its
 *    exports are the fields assigned or defined on it at statement start.
 * ==============================================================================
 */

'use strict';

const NAME = /^[A-Za-z_]\w*/;
const NUMBER = /^(?:0[xX][0-9a-fA-F.]+(?:[pP][+-]?\d+)?|\d*\.?\d+(?:[eE][+-]?\d+)?)/;
const LONG_BRACKET = /^\[(=*)\[/;
const TWO_CHAR_OPERATORS = new Set(['==', '~=', '<=', '>=', '..', '::', '//', '<<', '>>']);
const BRANCH_KEYWORDS = new Set(['if', 'elseif', 'while', 'for', 'repeat', 'and', 'or']);
const BLOCK_OPENERS = new Set(['if', 'do', 'repeat']);
const BLOCK_CLOSERS = new Set(['end', 'until']);

/** Moves the lexer to `end`, counting the newlines it passes. */
function advance(lx, end) {
	for (let k = lx.i; k < end; k++) if (lx.text[k] === '\n') lx.line++;
	lx.i = end;
}

/** The end of a long bracket opening at `at`, or -1 when none opens there. */
function longBracketEnd(text, at) {
	const m = LONG_BRACKET.exec(text.slice(at, at + 64));
	if (!m) return -1;
	const close = `]${m[1]}]`;
	const end = text.indexOf(close, at + m[0].length);
	return end === -1 ? text.length : end + close.length;
}

function push(lx, value, kind, length) {
	lx.tokens.push({ value, line: lx.line, kind });
	lx.i += length;
}

function lexComment(lx) {
	const end = lx.text[lx.i + 2] === '[' ? longBracketEnd(lx.text, lx.i + 2) : -1;
	if (end !== -1) return advance(lx, end);
	const nl = lx.text.indexOf('\n', lx.i);
	lx.i = nl === -1 ? lx.text.length : nl;
}

function lexLongString(lx) {
	const end = longBracketEnd(lx.text, lx.i);
	if (end === -1) return push(lx, '[', 'op', 1);
	lx.tokens.push({ value: 'STR', line: lx.line, kind: 'str' });
	advance(lx, end);
}

function lexQuoted(lx) {
	const quote = lx.text[lx.i];
	let k = lx.i + 1;
	while (k < lx.text.length && lx.text[k] !== quote && lx.text[k] !== '\n')
		k += lx.text[k] === '\\' ? 2 : 1;
	lx.tokens.push({ value: lx.text.slice(lx.i, k + 1), line: lx.line, kind: 'str' });
	advance(lx, Math.min(k + 1, lx.text.length));
}

function lexPattern(lx, pattern, kind) {
	const m = pattern.exec(lx.text.slice(lx.i, lx.i + 256));
	const value = m ? m[0] : lx.text[lx.i];
	push(lx, value, kind, value.length);
}

function lexOperator(lx) {
	const three = lx.text.slice(lx.i, lx.i + 3);
	const two = lx.text.slice(lx.i, lx.i + 2);
	const op = three === '...' ? three : TWO_CHAR_OPERATORS.has(two) ? two : lx.text[lx.i];
	push(lx, op, 'op', op.length);
}

/** Consumes one token, or the whitespace or comment before it. */
function lexStep(lx) {
	const c = lx.text[lx.i];
	const next = lx.text[lx.i + 1];
	if (c === '\n') {
		lx.line++;
		lx.i++;
	} else if (c === ' ' || c === '\t' || c === '\r') lx.i++;
	else if (c === '-' && next === '-') lexComment(lx);
	else if (c === '[' && (next === '[' || next === '=')) lexLongString(lx);
	else if (c === '"' || c === "'") lexQuoted(lx);
	else if (/[A-Za-z_]/.test(c)) lexPattern(lx, NAME, 'name');
	else if (/[0-9]/.test(c)) lexPattern(lx, NUMBER, 'num');
	else lexOperator(lx);
}

/**
 * Tokenizes Lua text; comments and strings are consumed first.
 * @param {string} text
 * @returns {{value: string, line: number, kind: string}[]}
 */
function luaTokens(text) {
	const lx = { text, i: 0, line: 1, tokens: [] };
	while (lx.i < text.length) lexStep(lx);
	return lx.tokens;
}

/** True when token k is a keyword, not a field name after `.` or `:`. */
function isKeyword(tokens, k) {
	const prev = tokens[k - 1];
	return (
		tokens[k].kind === 'name' &&
		!(prev && prev.kind === 'op' && (prev.value === '.' || prev.value === ':'))
	);
}

/**
 * The functions of a token stream with their length and complexity.
 * @param {object[]} tokens
 * @returns {{line: number, lines: number, complexity: number}[]}
 */
function functionsOf(tokens) {
	const functions = [];
	const blocks = [];
	const owners = [];
	tokens.forEach((t, k) => {
		if (!isKeyword(tokens, k)) return;
		if (t.value === 'function') {
			const fn = { line: t.line, lines: 1, complexity: 1 };
			functions.push(fn);
			blocks.push(fn);
			owners.push(fn);
		} else if (BLOCK_OPENERS.has(t.value)) blocks.push(t.value);
		else if (BLOCK_CLOSERS.has(t.value)) {
			const open = blocks.pop();
			if (open && typeof open === 'object') {
				open.lines = t.line - open.line + 1;
				owners.pop();
			}
		}
		if (BRANCH_KEYWORDS.has(t.value) && owners.length) owners[owners.length - 1].complexity++;
	});
	return functions;
}

/** The name of the table a module returns last, or null. */
function moduleTable(tokens) {
	for (let k = tokens.length - 2; k >= 0; k--)
		if (tokens[k].value === 'return' && tokens[k + 1].kind === 'name') return tokens[k + 1].value;
	return null;
}

/** The value of token k, or undefined past either end. */
const valueAt = (tokens, k) => (tokens[k] ? tokens[k].value : undefined);

/** The field name of `<table>.<name>` or `<table>:<name>` at token k, or null. */
function fieldAfter(tokens, k) {
	const sep = valueAt(tokens, k + 1);
	const field = tokens[k + 2];
	return (sep === '.' || sep === ':') && field && field.kind === 'name' ? field.value : null;
}

/** True when token k starts a statement (or follows `function` or `local`). */
function startsStatement(tokens, k) {
	const prev = tokens[k - 1];
	return (
		!prev || prev.line !== tokens[k].line || prev.value === 'function' || prev.value === 'local'
	);
}

/** The field token k defines on the module table (`M.f = …`, `function M.f`), or null. */
function definedField(tokens, k) {
	const field = fieldAfter(tokens, k);
	if (field === null || !startsStatement(tokens, k)) return null;
	const afterFunction = valueAt(tokens, k - 1) === 'function';
	const assigned = valueAt(tokens, k + 3) === '=' && valueAt(tokens, k + 4) !== '=';
	return afterFunction || assigned ? field : null;
}

/** The module token k requires (`require "x"`, `require("x")`), or null. */
function requiredModule(tokens, k) {
	if (tokens[k].value !== 'require' || tokens[k].kind !== 'name') return null;
	const arg = tokens[k + 1] && tokens[k + 1].value === '(' ? tokens[k + 2] : tokens[k + 1];
	return arg && arg.kind === 'str' && arg.value.length > 2 ? arg.value.slice(1, -1) : null;
}

/**
 * Reads one Lua file.
 * @param {string} text
 * @returns {{functions: object[], exports: string[], imports: string[], tokens: object[]}}
 */
function luaFacts(text) {
	const tokens = luaTokens(text);
	const table = moduleTable(tokens);
	const exports = new Set();
	const imports = [];
	tokens.forEach((t, k) => {
		const required = requiredModule(tokens, k);
		if (required) imports.push(required);
		const field = table && t.value === table ? definedField(tokens, k) : null;
		if (field) exports.add(field);
	});
	return { functions: functionsOf(tokens), exports: [...exports], imports, tokens };
}

module.exports = { luaFacts };
