// tools/mutation/tokens.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Tokenizers
 * DESCRIPTION:
 * Splits Lua and AutoHotkey v2 source into the tokens the mutation operators
 * read. Comments are dropped, so no mutant ever changes one.
 *
 * FEATURES & RATIONALE:
 * 1. Every token keeps its offsets: a mutant is one replaced range of the
 *    original text, and nothing else of the file moves.
 * 2. No grammar: a mutant that does not load is discarded by the interpreter
 *    itself, which knows its language better than a second parser would.
 * 3. An AutoHotkey continuation section is text, often another language: it is
 *    part of the string it stands in, or one opaque token outside a string.
 * ==============================================================================
 */

'use strict';

const LUA_OPERATOR = /\.\.\.|\.\.|==|~=|<=|>=|<<|>>|\/\/|::|[-+*/%^#&~|<>=(){}[\];:,.]/y;
const AHK_OPERATOR =
	/>>>=|\/\/=|<<=|>>=|>>>|\*\*|\?\?=|!==|\?\?|:=|\+=|-=|\*=|\/=|\.=|\|=|&=|\^=|==|!=|~=|<=|>=|=>|&&|\|\||\+\+|--|<<|>>|\/\/|[-+*/<>=!~&|^?:.,(){}[\]%#]/y;
const NAME = /[\p{L}_][\p{L}\p{N}_]*/uy;
const NUMBER = /0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/y;
const LUA_LONG = /\[(=*)\[/y;

/** Matches a sticky expression at an offset. */
function at(expression, source, offset) {
	expression.lastIndex = offset;
	return expression.exec(source);
}

/**
 * Whether a line opens an AutoHotkey continuation section: « ( » and its options.
 * A parenthesis among them, outside « Join », makes it the start of an expression.
 */
function opensSection(line) {
	const text = line.trim();
	if (!text.startsWith('(')) return false;
	const options = text.slice(1).replace(/(^|\s);.*$/, '');
	return options.split(/\s+/).every((word) => /^join/i.test(word) || !/[()]/.test(word));
}

/** The offset of the « ) » closing a section whose « ( » line ends at an offset. */
function sectionClose(source, from) {
	const close = /^[ \t]*\)/gm;
	close.lastIndex = from;
	const found = close.exec(source);
	return found ? found.index + found[0].length - 1 : source.length;
}

/**
 * The closing « ) » of the section the next line of code after a newline opens, or
 * null: a string left open at the end of its line goes on there.
 */
function ahkSectionAfter(source, newline) {
	const next = /^(?![ \t\r]*(?:;.*)?$).+$/gm;
	next.lastIndex = newline + 1;
	const line = next.exec(source);
	return line && opensSection(line[0]) ? sectionClose(source, next.lastIndex) : null;
}

/** The end of a section opening a line outside any string, or null. */
function ahkSection(source, start) {
	const before = source.slice(source.lastIndexOf('\n', start - 1) + 1, start);
	if (source[start] !== '(' || !/^\uFEFF?[ \t]*$/.test(before)) return null;
	const newline = source.indexOf('\n', start);
	if (newline === -1 || !opensSection(source.slice(start, newline))) return null;
	return Math.min(sectionClose(source, newline) + 1, source.length);
}

/** The end of a quoted string, or -1 when its line ends first and nothing carries it on. */
function quotedEnd(source, start, { escape, sectionAfter }) {
	const quote = source[start];
	for (let index = start + 1; index < source.length; index += 1) {
		if (source[index] === escape) index += 1;
		else if (source[index] === quote) return index + 1;
		else if (source[index] === '\n') {
			const close = sectionAfter(source, index);
			if (close === null) return -1;
			index = close;
		}
	}
	return -1;
}

/** The end of a Lua long bracket opened at an offset, or null when none opens. */
function longEnd(source, start) {
	const open = at(LUA_LONG, source, start);
	if (!open) return null;
	const close = source.indexOf(`]${open[1]}]`, start);
	return close === -1 ? source.length : close + open[1].length + 2;
}

/** The end of a Lua comment at an offset, or null. */
function luaComment(source, start) {
	if (!source.startsWith('--', start)) return null;
	const long = longEnd(source, start + 2);
	if (long !== null) return long;
	const end = source.indexOf('\n', start);
	return end === -1 ? source.length : end;
}

/** The end of an AutoHotkey comment at an offset, or null. */
function ahkComment(source, start) {
	const lineStart = /^[ \t]*$/.test(
		source.slice(source.lastIndexOf('\n', start - 1) + 1, start).replace('\uFEFF', '')
	);
	if (lineStart && source.startsWith('/*', start)) {
		const close = source.indexOf('*/', start);
		return close === -1 ? source.length : close + 2;
	}
	if (source[start] !== ';' || !(lineStart || /\s/.test(source[start - 1]))) return null;
	const end = source.indexOf('\n', start);
	return end === -1 ? source.length : end;
}

const DIALECTS = {
	lua: {
		comment: luaComment,
		long: longEnd,
		section: () => null,
		sectionAfter: () => null,
		escape: '\\',
		operator: LUA_OPERATOR
	},
	ahk: {
		comment: ahkComment,
		long: () => null,
		section: ahkSection,
		sectionAfter: ahkSectionAfter,
		escape: '`',
		operator: AHK_OPERATOR
	}
};

/**
 * Tokenizes a source file.
 * @param {string} source File text.
 * @param {'lua'|'ahk'} language Its language.
 * @returns {{type: 'name'|'number'|'string'|'section'|'operator', text: string, start: number, end: number, line: number, endLine: number}[]}
 */
function tokenize(source, language) {
	const dialect = DIALECTS[language];
	if (!dialect) throw new Error(`no tokenizer for ${language}`);
	const tokens = [];
	let line = 1;
	let counted = 0;
	const push = (type, start, end) => {
		for (; counted < start; counted += 1) if (source[counted] === '\n') line += 1;
		const text = source.slice(start, end);
		const endLine = line + text.split('\n').length - 1;
		tokens.push({ type, text, start, end, line, endLine });
	};
	for (let offset = 0; offset < source.length; ) {
		if (/\s|\uFEFF/.test(source[offset])) {
			offset += 1;
			continue;
		}
		const comment = dialect.comment(source, offset);
		if (comment !== null) {
			offset = comment;
			continue;
		}
		let type = 'string';
		let end = dialect.long(source, offset);
		if (end === null && /["']/.test(source[offset])) end = quotedEnd(source, offset, dialect);
		const section = end === null ? dialect.section(source, offset) : null;
		if (section !== null) [type, end] = ['section', section];
		if (end === null || end === -1) {
			const found = [
				['number', NUMBER],
				['name', NAME],
				['operator', dialect.operator]
			]
				.map(([kind, expression]) => [kind, at(expression, source, offset)])
				.find(([, match]) => match);
			// An unterminated quote or a hotstring's free text: no mutant there.
			if (!found) {
				offset += 1;
				continue;
			}
			type = found[0];
			end = offset + found[1][0].length;
		}
		push(type, offset, end);
		offset = end;
	}
	return tokens;
}

module.exports = { tokenize };
