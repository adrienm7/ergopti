// tools/lib/path-literals/lexer.cjs

/**
 * ==============================================================================
 * MODULE: Comment And String Regions
 * DESCRIPTION:
 * Splits a source text into its comments, its strings and the code between
 * them, for the languages the repository holds besides JavaScript (which has a
 * real parser, javascript.cjs). The path codemod asks where a literal stands:
 * a comment takes an id in braces, a string takes the reader of its language.
 *
 * FEATURES & RATIONALE:
 * 1. One engine, one table: a language is a list of region forms, tried in
 *    order at each place, so adding one adds data and no code.
 * 2. Whole coverage: the regions of a text touch each other and cover it, so no
 *    offset is without an answer.
 * 3. An unclosed region throws: a text the table reads wrongly must stop the
 *    codemod, not be rewritten.
 * 4. An expression inside a string (`$(…)`, `\(…)`) is skipped with its own
 *    quotes, which do not end the string around it.
 * ==============================================================================
 */

'use strict';

/**
 * One form of region.
 * @typedef {object} Form
 * @property {'comment'|'string'} type What it is.
 * @property {RegExp} open Sticky pattern of its opening.
 * @property {(m: RegExpExecArray) => RegExp} close Global pattern of its end.
 * @property {'interpolated'|'raw'} [text] Whether its text can hold an expression.
 * @property {RegExp} [expression] Sticky pattern that opens an expression in it.
 */

/**
 * One region of a text.
 * @typedef {object} Region
 * @property {'comment'|'string'|'code'} type
 * @property {number} start
 * @property {number} end
 * @property {string} open The opening mark, empty for code.
 * @property {string} close The closing mark, empty for code and a line comment.
 * @property {string} [text] The form's `text`.
 */

const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** A comment that ends with its line. */
const line = (mark) => ({ type: 'comment', open: new RegExp(mark, 'y'), close: () => /(?=\n)|$/g });
/** A comment between two marks. */
const block = (open, close) => ({
	type: 'comment',
	open: new RegExp(open, 'y'),
	close: () => new RegExp(close, 'g')
});
/** A quoted text whose escape character protects the next one; the quote alone ends it. */
const quoted = (quote, escape, text = 'raw', prefix = '') => ({
	type: 'string',
	text,
	open: new RegExp(prefix + esc(quote), 'y'),
	close: () =>
		new RegExp(
			escape ? `(?:${esc(escape)}[^]|(?!${esc(quote)})[^])*?${esc(quote)}` : esc(quote),
			'g'
		)
});
/** A quoted text that can hold an expression in parentheses, opened by a mark. */
const interpolated = (quote, escape, mark) => ({
	...quoted(quote, escape, 'interpolated'),
	expression: new RegExp(`${esc(mark)}\\(`, 'y'),
	escape
});

const C_COMMENTS = [line('//'), block('/\\*', '\\*/')];
const DOUBLE = quoted('"', '\\');
const SINGLE = quoted("'", '\\');
const PYTHON_PREFIX = '(?<![\\w])[rRbBuUfF]{0,2}';

/** The forms of each language, tried in order. */
const LANGUAGES = {
	python: [
		line('#'),
		...['"""', "'''", '"', "'"].map((quote) => quoted(quote, '\\', 'raw', PYTHON_PREFIX))
	],
	lua: [
		{
			type: 'comment',
			open: /--\[(=*)\[/y,
			close: (m) => new RegExp(`\\]${m[1]}\\]`, 'g')
		},
		line('--'),
		{
			type: 'string',
			text: 'raw',
			open: /\[(=*)\[/y,
			close: (m) => new RegExp(`\\]${m[1]}\\]`, 'g')
		},
		DOUBLE,
		SINGLE
	],
	autohotkey: [
		line('(?<=^|\\s);'),
		block('(?<=^[ \\t]*)/\\*', '^[ \\t]*\\*/|\\*/[ \\t]*$'),
		quoted('"', '`'),
		quoted("'", '`')
	],
	shell: [
		line('(?<=^|[\\s;(])#'),
		{ type: 'code', open: /\\[^]/y, close: () => /(?:)/g },
		{
			type: 'string',
			text: 'raw',
			open: /<<-?\s*(['"\\])(\w+)\1?[^\n]*\n/y,
			close: (m) => new RegExp(`^\\t*${m[2]}$`, 'gm')
		},
		{
			type: 'string',
			text: 'interpolated',
			open: /<<-?\s*([A-Za-z_]\w*)[^\n]*\n/y,
			close: (m) => new RegExp(`^\\t*${m[1]}$`, 'gm')
		},
		interpolated('"', '\\', '$'),
		quoted("'", '')
	],
	powershell: [
		block('<#', '#>'),
		line('(?<=^|[\\s;({])#'),
		{ type: 'string', text: 'interpolated', open: /@"[ \t]*\n/y, close: () => /^"@/gm },
		{ type: 'string', text: 'raw', open: /@'[ \t]*\n/y, close: () => /^'@/gm },
		interpolated('"', '`', '$'),
		quoted("'", '')
	],
	swift: [
		...C_COMMENTS,
		{ type: 'string', text: 'raw', open: /#"/y, close: () => /"#/g },
		interpolated('"""', '\\', '\\'),
		interpolated('"', '\\', '\\')
	],
	java: [...C_COMMENTS, quoted('"""', '\\'), DOUBLE, SINGLE],
	go: [...C_COMMENTS, quoted('`', ''), DOUBLE, SINGLE],
	c: [...C_COMMENTS, DOUBLE, SINGLE],
	csharp: [...C_COMMENTS, quoted('"', '', 'raw', '\\$?@'), DOUBLE, SINGLE],
	css: [block('/\\*', '\\*/'), DOUBLE, SINGLE],
	sql: [line('--'), block('/\\*', '\\*/'), quoted("'", ''), quoted('"', '')],
	toml: [line('#'), quoted('"""', '\\'), quoted("'''", ''), DOUBLE, quoted("'", '')],
	yaml: [line('(?<=^|\\s)#')],
	xml: [block('<!--', '-->')],
	plain: []
};

/**
 * Splits a text into regions.
 * @param {string} text The source.
 * @param {string} language A key of the table.
 * @returns {Region[]} Contiguous regions covering the text.
 * @throws {Error} When the language is unknown or a region is never closed.
 */
function regionsOf(text, language) {
	if (!Object.hasOwn(LANGUAGES, language)) throw new Error(`no region table for "${language}"`);
	const forms = LANGUAGES[language].map((form) => ({
		...form,
		open: new RegExp(form.open.source, 'ym')
	}));
	const regions = [];
	let codeStart = 0;
	let at = 0;
	const code = (end) => {
		if (end > codeStart) regions.push({ type: 'code', start: codeStart, end, open: '', close: '' });
	};
	while (at < text.length) {
		const hit = openingAt(text, at, forms);
		if (!hit) {
			at++;
			continue;
		}
		const { form, opened } = hit;
		const from = at + opened[0].length;
		if (form.type === 'code') {
			at = from;
			continue;
		}
		const closed = form.expression
			? closeAround(text, from, form, opened[0])
			: closeAfter(text, from, form.close(opened));
		if (!closed) throw new Error(`${language}: a ${form.type} opened at offset ${at} never closes`);
		const { end } = closed;
		code(at);
		regions.push({
			type: form.type,
			start: at,
			end,
			open: opened[0],
			close: closed.mark,
			text: form.text
		});
		at = codeStart = end;
	}
	code(text.length);
	return regions;
}

/** The first match of a closing pattern. */
function closeAfter(text, from, close) {
	const ending = new RegExp(close.source, 'gm');
	ending.lastIndex = from;
	const closed = ending.exec(text);
	if (!closed) return null;
	// The pattern of a quoted text also takes its content: the mark is its last character.
	const end = closed.index + closed[0].length;
	return { end, mark: closed[0].slice(-1) };
}

/** The closing quote of a text that holds expressions, each skipped with its quotes. */
function closeAround(text, from, { expression, escape }, quote) {
	let at = from;
	while (at < text.length) {
		if (text.startsWith(quote, at)) return { end: at + quote.length, mark: quote };
		expression.lastIndex = at;
		const inner = expression.exec(text);
		if (inner) at = afterExpression(text, at + inner[0].length, escape);
		else at += text[at] === escape ? 2 : 1;
	}
	return null;
}

/** The place after the parenthesis that closes an expression. */
function afterExpression(text, from, escape) {
	let depth = 1;
	let quote = '';
	for (let at = from; at < text.length; at++) {
		const c = text[at];
		if (c === escape) at++;
		else if (quote) quote = c === quote ? '' : quote;
		else if (c === '"' || c === "'") quote = c;
		else if (c === '(') depth++;
		else if (c === ')' && --depth === 0) return at + 1;
	}
	return text.length;
}

/** The first form that opens at a place. */
function openingAt(text, at, forms) {
	for (const form of forms) {
		form.open.lastIndex = at;
		const opened = form.open.exec(text);
		if (opened) return { form, opened };
	}
	return null;
}

module.exports = { LANGUAGES, regionsOf };
