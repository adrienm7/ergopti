// tools/mutation/ahk-syntax.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Syntax for Mutation
 * DESCRIPTION:
 * Finds where an expression, a condition and a function of an AutoHotkey v2
 * source end. AutoHotkey ends most statements with their line and joins lines by
 * their operators, so each caller reading lines by itself would cut some short.
 * ==============================================================================
 */

'use strict';

const { tokenize } = require('./tokens.cjs');

const NOT_FUNCTIONS = /^(?:if|while|for|switch|catch|return|loop|until|and|or|not|in|is)$/i;
const CLOSERS = { '(': ')', '[': ']', '{': '}' };
// The index of what is not there: no token stands at it, nor just after it.
const NONE = -Infinity;
// A line starting or ending with one of these goes on.
const JOINS = /^(?:and|or|is|in|\.|,|\?|:|&&|\|\||(?!\+\+|--)[-+*/<>=|&^]+|\?\?|:=|\.=)$/i;

/** Whether a token starting at an offset is the first of its line, at column 0. */
const opensLine = (source, start) =>
	/^\uFEFF?$/.test(source.slice(source.lastIndexOf('\n', start - 1) + 1, start));

/** The index of the token closing the bracket at an index, that very one for any other token, or NONE. */
function closing(tokens, open) {
	let depth = 0;
	for (let index = open; index < tokens.length; index += 1) {
		if (CLOSERS[tokens[index].text]) depth += 1;
		else if (Object.values(CLOSERS).includes(tokens[index].text)) depth -= 1;
		if (depth <= 0) return index;
	}
	return NONE;
}

/** The index of the last token of the expression starting at an index, or NONE. */
function expressionEnd(tokens, start) {
	for (let index = start; ; index += 1) {
		index = closing(tokens, index);
		if (index === NONE) return NONE;
		const next = tokens[index + 1];
		const goesOn = next && (JOINS.test(next.text) || JOINS.test(tokens[index].text));
		if (!next || [',', ')', ']', '}'].includes(next.text)) return index;
		if (next.line > tokens[index].endLine && !goesOn) return index;
	}
}

/** The index where the body of the function named at an index opens, or undefined. */
function bodyOpening(tokens, index) {
	const { type, text, line } = tokens[index];
	if (type !== 'name' || NOT_FUNCTIONS.test(text)) return undefined;
	const before = tokens[index - 1];
	const starts = !before || before.endLine < line || /^(?:static|\{)$/i.test(before.text);
	if (!starts) return undefined;
	const next = tokens[index + 1]?.text;
	if (next === '(' || next === '[') {
		const close = closing(tokens, index + 1);
		return close === NONE ? undefined : close + 1;
	}
	// A property and its get and set have no parameters.
	return next === '=>' || (/^(?:get|set)$/i.test(text) && next === '{') ? index + 1 : undefined;
}

/** The index of the token a report follows: a bare « global » must stay the first line. */
function bodyStart(tokens, open) {
	const [scope, next] = [tokens[open + 1], tokens[open + 2]];
	return /^(?:global|local|static)$/i.test(scope.text) && next.line > scope.line ? open + 1 : open;
}

/**
 * Lists the functions, methods and accessors of a source file.
 * @param {string} source File text.
 * @returns {{name: string, start: number, end: number, body: number, arrow: boolean}[]}
 *   Offsets of the whole definition, and of what follows its « { » or « => ».
 */
function listFunctions(source) {
	const tokens = tokenize(source, 'ahk');
	const found = [];
	tokens.forEach((token, index) => {
		const open = bodyOpening(tokens, index);
		const kind = tokens[open]?.text;
		if (!['{', '=>'].includes(kind)) return;
		const arrow = kind === '=>';
		const last = arrow ? expressionEnd(tokens, open + 1) : closing(tokens, open);
		if (last === NONE) return;
		const { start } = token;
		const body = tokens[bodyStart(tokens, open)].end;
		found.push({ name: token.text, start, end: tokens[last].end, body, arrow });
	});
	return found;
}

/** The innermost function holding an offset, or null at the top level of the file. */
function functionAt(functions, offset) {
	const around = functions.filter(({ start, end }) => start <= offset && offset < end);
	return around.at(-1) || null;
}

/** The index of the last token before the « { » opening a block, or of the condition's line, or NONE. */
function headEnd(tokens, start) {
	let index = start;
	while (index < tokens.length) {
		const { text, line } = tokens[index];
		const next = tokens[index + 1];
		if (text === '{' && (!next || next.line > line)) return index - 1;
		index = closing(tokens, index);
		if (index === NONE) return NONE;
		const after = tokens[index + 1];
		if (!after || after.text === '}') return index;
		if (after.line > tokens[index].endLine && expressionEnd(tokens, index) === index) return index;
		index += 1;
	}
	return NONE;
}

module.exports = {
	CLOSERS,
	closing,
	expressionEnd,
	functionAt,
	headEnd,
	listFunctions,
	NONE,
	opensLine
};
