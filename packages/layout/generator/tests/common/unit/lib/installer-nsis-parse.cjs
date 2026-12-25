// packages/layout/generator/tests/common/unit/lib/installer-nsis-parse.cjs

/**
 * ==============================================================================
 * MODULE: NSIS Script Parser For Installer Tests
 * DESCRIPTION:
 * Reads a script into its top-level directives, macros, functions and
 * sections, and a body into a statement tree. An unbalanced block or a badly
 * quoted string is refused, as makensis would refuse it.
 * ==============================================================================
 */

'use strict';

/** The tokens of one line, each with its quoting removed but its `$` sequences kept. */
function tokenize(line) {
	const tokens = [];
	let i = 0;
	while (i < line.length) {
		if (/\s/.test(line[i])) {
			i++;
			continue;
		}
		const quote = `"'\``.includes(line[i]) ? line[i] : null;
		const start = quote ? i + 1 : i;
		const end = tokenEnd(line, start, quote);
		tokens.push(line.slice(start, end));
		i = quote ? end + 1 : end;
	}
	return tokens;
}

/** Where a token ends: at its closing quote, else at the next blank. */
function tokenEnd(line, start, quote) {
	const ends = (at) => (quote ? line[at] === quote : /\s/.test(line[at]));
	let at = start;
	while (at < line.length && !ends(at))
		at += line.startsWith('$\\', at) ? 3 : line.startsWith('$$', at) ? 2 : 1;
	if (quote && line[at] !== quote) throw new Error(`nsis: unterminated string: ${line}`);
	if (quote && at + 1 < line.length && !/\s/.test(line[at + 1]))
		throw new Error(`nsis: text after a closing quote: ${line}`);
	return at;
}

const BLOCKS = {
	Function: { map: 'functions', end: 'FunctionEnd' },
	Section: { map: 'sections', end: 'SectionEnd' },
	'!macro': { map: 'macros', end: '!macroend' }
};

/** Splits a script into its top-level directives, macros, functions and sections. */
function split(script) {
	const parts = { preamble: [], macros: new Map(), functions: new Map(), sections: new Map() };
	let block = null;
	for (const raw of script.split('\n')) {
		const line = raw.trim();
		if (line === '' || line.startsWith(';')) continue;
		const [head, name, ...params] = tokenize(line);
		if (block) {
			if (head === block.end) block = null;
			else block.lines.push(line);
		} else if (Object.hasOwn(BLOCKS, head)) {
			const { map, end } = BLOCKS[head];
			if (parts[map].has(name)) throw new Error(`nsis: duplicate ${name}`);
			block = { lines: [], end, params };
			parts[map].set(name, block);
		} else parts.preamble.push(line);
	}
	if (block) throw new Error(`nsis: missing ${block.end}`);
	return parts;
}

/** Replaces every !insertmacro by the macro's body, its parameters substituted. */
function expand(lines, macros) {
	return lines.flatMap((line) => {
		const [head, name, ...args] = tokenize(line);
		if (head !== '!insertmacro') return [line];
		const macro = macros.get(name);
		if (!macro || macro.params.length !== args.length) throw new Error(`nsis: macro ${line}`);
		const fill = (body) =>
			macro.params.reduce((text, p, i) => text.split(`\${${p}}`).join(args[i]), body);
		return expand(macro.lines.map(fill), macros);
	});
}

// The words that end a list of statements.
const ENDS = new Set([
	'${ElseIf}',
	'${Else}',
	'${EndIf}',
	'${Loop}',
	'${LoopUntil}',
	'${EndWhile}',
	'${OrIf}',
	'${OrIfNot}'
]);

const peek = (state) => state.rows[state.at]?.[0];

function statements(state) {
	const list = [];
	while (state.at < state.rows.length && !ENDS.has(peek(state))) list.push(statement(state));
	return list;
}

function close(state, ...words) {
	if (!words.includes(peek(state))) throw new Error(`nsis: expected ${words.join(' or ')}`);
	return state.rows[state.at++];
}

/** The body of a loop, in which ${Break} is allowed. */
function loopBody(state) {
	state.loops++;
	const body = statements(state);
	state.loops--;
	return body;
}

/** A condition and the ${OrIf} lines that follow it: any of them holds. */
function conditions(state, first, negate) {
	const list = [{ tokens: first, negate }];
	while (['${OrIf}', '${OrIfNot}'].includes(peek(state))) {
		const [word, ...tokens] = state.rows[state.at++];
		list.push({ tokens, negate: word === '${OrIfNot}' });
	}
	return list;
}

function ifStatement(state, head, args) {
	const any = conditions(state, args, head === '${IfNot}');
	const branches = [{ any, body: statements(state) }];
	while (peek(state) === '${ElseIf}') {
		const tokens = state.rows[state.at++].slice(1);
		branches.push({ any: conditions(state, tokens, false), body: statements(state) });
	}
	let otherwise = [];
	if (peek(state) === '${Else}') {
		state.at++;
		otherwise = statements(state);
	}
	close(state, '${EndIf}');
	return { op: 'if', branches, otherwise };
}

function statement(state) {
	const [head, ...args] = state.rows[state.at++];
	if (head === '${If}' || head === '${IfNot}') return ifStatement(state, head, args);
	if (head === '${Do}') {
		const body = loopBody(state);
		const [word, ...until] = close(state, '${Loop}', '${LoopUntil}');
		return { op: 'do', body, until: word === '${LoopUntil}' ? until : undefined };
	}
	if (head === '${While}') {
		const body = loopBody(state);
		close(state, '${EndWhile}');
		return { op: 'while', test: args, body };
	}
	if (head === '${Break}') {
		if (state.loops === 0) throw new Error('nsis: ${Break} outside a loop');
		return { op: 'break' };
	}
	return { op: 'run', head, args };
}

/** The statement tree of a body; every block must be closed by its own word. */
function parse(lines) {
	const state = { rows: lines.map(tokenize), at: 0, loops: 0 };
	const tree = statements(state);
	if (state.at !== state.rows.length) throw new Error(`nsis: unexpected ${peek(state)}`);
	return tree;
}

module.exports = { tokenize, split, expand, parse };
