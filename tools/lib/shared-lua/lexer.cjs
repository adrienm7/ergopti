// tools/lib/shared-lua/lexer.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, Tokens
 * DESCRIPTION:
 * Cuts the small Lua that codegen-learned.cjs translates into tokens. A « --- »
 * comment is kept with the token it stands before, since it carries the types,
 * or with the line it ends (« --- @type »); any other comment is dropped.
 * ==============================================================================
 */

'use strict';

const KEYWORDS = new Set(
	'and break do else elseif end false for function if in local nil not or return then true while'.split(
		' '
	)
);

const TOKEN =
	/(?<space>\s+)|(?<comment>--[^\n]*)|(?<text>"(?:[^"\\\n]|\\.)*")|(?<number>\d+)|(?<name>[A-Za-z_]\w*)|(?<sign>\.\.|==|~=|<=|>=|[-+*<>=#(){}[\],.])/y;

/** What the subset does not have, with the line that has it. */
class Refused extends Error {
	/**
	 * @param {string} message What is refused.
	 * @param {number} line Where.
	 */
	constructor(message, line) {
		super(`line ${line}: ${message}`);
	}
}

/**
 * Files a comment: with the statement it ends, or for the next token.
 * @param {string} comment The comment, dashes included.
 * @param {number} line Its line.
 * @param {object[]} tokens The tokens so far.
 * @param {(string|null)[]} notes The lines for the next token.
 */
function fileComment(comment, line, tokens, notes) {
	if (!comment.startsWith('---')) return;
	const text = comment.slice(3).trim();
	const last = tokens.at(-1);
	if (last?.line === line && text.startsWith('@type ')) last.type = text.slice(6).trim();
	else notes.push(text);
}

/**
 * @param {string} source Lua.
 * @returns {{kind: string, value: string, line: number, notes: (string|null)[], type?: string}[]} The tokens, an « end » one last.
 */
function tokens(source) {
	const out = [];
	let notes = [];
	let line = 1;
	TOKEN.lastIndex = 0;
	while (TOKEN.lastIndex < source.length) {
		const at = TOKEN.lastIndex;
		const found = TOKEN.exec(source);
		if (!found) throw new Refused(`« ${source[at]} » is not in the subset`, line);
		const [kind, value] = Object.entries(found.groups).find(([, text]) => text !== undefined);
		if (kind === 'comment') fileComment(value, line, out, notes);
		else if (kind === 'space') {
			// A blank line ends what a comment is about.
			if (value.split('\n').length > 2) notes.push(null);
		} else {
			const word = kind === 'name' && KEYWORDS.has(value) ? 'keyword' : kind;
			out.push({ kind: word, value, line, notes });
			notes = [];
		}
		line += value.split('\n').length - 1;
	}
	out.push({ kind: 'end', value: 'the end of the file', line, notes });
	return out;
}

module.exports = { Refused, tokens };
