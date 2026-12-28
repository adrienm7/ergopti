// tools/mutation/shell-mutants.cjs

/**
 * ==============================================================================
 * MODULE: Shell Mutant List
 * DESCRIPTION:
 * Lists the mutants of a Bash or POSIX shell script: conditions, comparisons,
 * file tests, `&&` and `||`, exit statuses, defaults, the strict options,
 * one-line commands and case patterns.
 *
 * FEATURES & RATIONALE:
 * 1. A small scanner marks which characters are code, so nothing is changed
 *    inside a comment, a string or a here-document. A `$(...)` inside a string
 *    is code again.
 * 2. A mutant that does not parse is dropped later by `bash -n`, so the
 *    operators stay plain.
 * 3. Expansions are not unquoted: only a path holding a space could tell, and
 *    no check of the installer uses one yet.
 * ==============================================================================
 */

'use strict';

const CODE = 'c';
const DOUBLE = 'd';
const OTHER = 'o';

/** The here-document delimiters a line of code opens, in order. */
const HEREDOC = /<<(-?)\s*(?:'([\w-]+)'|"([\w-]+)"|\\?([A-Za-z_][\w-]*))/y;

/** Follows the parentheses of a code character; a `)` may close a `$(`. */
function parenthesis(stack, ch) {
	const frame = stack[stack.length - 1];
	if (ch === '(') frame.depth += 1;
	else if (ch !== ')') return;
	else if (frame.depth > 0) frame.depth -= 1;
	else if (stack.length > 1) stack.pop();
}

/** Remembers the here-document a `<<` at `at` opens. */
function opensHeredoc(source, at, pending) {
	HEREDOC.lastIndex = at;
	const opened = HEREDOC.exec(source);
	if (opened && source[at - 1] !== '<')
		pending.push({ tabs: opened[1] === '-', word: opened[2] || opened[3] || opened[4] });
}

/** Reads the unquoted character at `i`; returns where the next one starts. */
function readCode(source, i, { mark, stack, pending }) {
	const ch = source[i];
	const find = (what) => {
		const at = source.indexOf(what, i + 1);
		return at === -1 ? source.length : at;
	};
	if (ch === "'") return Math.min(find("'") + 1, source.length);
	if (ch === '#' && (i === 0 || /[\s;&|(]/.test(source[i - 1]))) return find('\n');
	if (ch === '"') {
		mark[i] = DOUBLE;
		stack.push({ quoted: true });
		return i + 1;
	}
	mark[i] = CODE;
	if (ch === '\n' && pending.length > 0) return skipHeredocs(source, i + 1, pending.splice(0));
	if (ch === '<') opensHeredoc(source, i, pending);
	else parenthesis(stack, ch);
	return i + 1;
}

/**
 * Marks every character of a script as code, inside double quotes, or neither.
 * @param {string} source Script text.
 * @returns {string[]} One mark per character.
 */
function marks(source) {
	const mark = new Array(source.length).fill(OTHER);
	// Each frame is one quoting level: code, or a double-quoted string.
	const state = { mark, stack: [{ quoted: false, depth: 0 }], pending: [] };
	let i = 0;
	while (i < source.length) {
		const frame = state.stack[state.stack.length - 1];
		const ch = source[i];
		if (ch === '\\') {
			mark[i] = mark[i + 1] = frame.quoted ? DOUBLE : CODE;
			i += 2;
		} else if (ch === '$' && source[i + 1] === '(') {
			mark[i] = mark[i + 1] = CODE;
			state.stack.push({ quoted: false, depth: 0 });
			i += 2;
		} else if (frame.quoted) {
			mark[i] = DOUBLE;
			if (ch === '"') state.stack.pop();
			i += 1;
		} else i = readCode(source, i, state);
	}
	return mark;
}

/** The offset after the bodies of the here-documents starting at `from`. */
function skipHeredocs(source, from, documents) {
	let at = from;
	for (const { tabs, word } of documents) {
		while (at < source.length) {
			const end = source.indexOf('\n', at);
			const stop = end === -1 ? source.length : end;
			const line = source.slice(at, stop);
			at = stop + 1;
			if ((tabs ? line.replace(/^\t+/, '') : line) === word) break;
		}
	}
	return Math.min(at, source.length);
}

const SWAPS = {
	'=': '!=',
	'==': '!=',
	'!=': '=',
	'-eq': '-ne',
	'-ne': '-eq',
	'-lt': '-le',
	'-le': '-lt',
	'-gt': '-ge',
	'-ge': '-gt',
	'-z': '-n',
	'-n': '-z'
};
const COMPARISON = /(?<=\s)(==|!=|=|-eq|-ne|-lt|-le|-gt|-ge|-z|-n)(?=\s)/g;
// A bracketed test on one line; `[[` first so it is taken whole.
const BRACKET = /(?<=^|[\s;&|(!])(\[\[ [^\n]*? \]\]|\[ [^\n]*? \])(?=$|[\s;&|)])/gm;
const FILE_TEST = /(?<=[\s[])-[efdxrwsL](?=\s)/;
const CONDITION = /(?<=^|[;&|]\s|^[\t ]*|then |else |do )(if|elif|while|until)([\t ]+)(! )?/gm;
const LOGIC = /&&|\|\|/g;
const GUARD =
	/[\t ]*\|\|[\t ]*(?:true|:|return(?: \d+)?|exit(?: \d+)?|continue|break)(?=$|[\s;)}])/gm;
const STATUS = /(?<=^|[\s;&|{(])(return|exit) (\d+)(?=$|[\s;&|)}])/gm;
const JUMP = /(?<=^|[\s;&|{(])(break|continue)(?=$|[\s;&|)}])/gm;
const DEFAULT = /\$\{(?:[A-Za-z_]\w*|\d+)(:-|:=|-|=)([^{}\n]+)\}/g;
const STRICT = /(?<=^[\t ]*set )(-[a-z]*[eu][a-z]*(?:[\t ]+pipefail)?)(?=$|[\s;])/gm;
// The pattern a line of a `case` opens with.
const PATTERN = /^([^\s()#;][^()\n]*?)\)(?=$|[\t ])/;
// What a line must not start with to be a command that can be replaced by `:`.
const KEYWORD =
	/^(?:if|then|elif|else|fi|for|while|until|do|done|case|esac|in|function|select|time|set|local|declare|readonly|export|return|exit|break|continue|\{|\}|\(|\)|:)(?:$|[\s;])/;

/** Each strict option of a `set` line, removed one at a time. */
function relaxations(options) {
	const found = [];
	const [flags, pipefail] = options.split(/[\t ]+/);
	for (const letter of ['e', 'u']) {
		if (!flags.includes(letter)) continue;
		let rest = flags.replace(letter, '');
		// `-o` takes the word after it: it goes when nothing follows it.
		if (rest === '-') rest = '-o';
		found.push(pipefail ? `${rest} ${pipefail}` : rest === '-o' ? '--' : rest);
	}
	// The flags hold e or u, so without their o they never shrink to a bare dash.
	if (pipefail) found.push(flags.replace('o', ''));
	return found;
}

/** Whether a whole line is one simple command that stands alone. */
function isCommand(line, previous) {
	const text = line.trim();
	if (!text || KEYWORD.test(text)) return false;
	if (/(?:\\|&&|\|\||\||\{|\(|\bthen|\bdo|\belse|;;)$/.test(text) || /\\$/.test(previous))
		return false;
	if (/^[A-Za-z_]\w*[\t ]*\(\)/.test(text) || /^[^\s()]+\)/.test(text) || /<<(?!<)/.test(text))
		return false;
	if (/(?:^|\s)(?:fi|done|esac|\})(?:$|\s|;)/.test(text)) return false;
	return /^[A-Za-z_.[!"$/~-]/.test(text);
}

/** The mutants of whole lines: case patterns and one-line commands. */
function lineMutants(source, mark, add) {
	let cases = 0;
	let offset = 0;
	let previous = '';
	for (const line of source.split('\n')) {
		const at = offset + line.length - line.trimStart().length;
		const text = line.trim();
		if (mark[at] === CODE || mark[at] === DOUBLE) {
			const [, pattern] = (cases > 0 && PATTERN.exec(text)) || [];
			if (/^case\s.*\sin$/.test(text)) cases += 1;
			else if (/^esac\b/.test(text)) cases -= 1;
			else if (pattern && pattern !== '*') add('pattern', at, at + pattern.length, '__never__');
			if (mark[offset + line.length] !== DOUBLE && isCommand(line, previous))
				add('statement', at, at + text.length, ':');
		}
		previous = line;
		offset += line.length + 1;
	}
}

/**
 * Lists the mutants of one shell script, in source order.
 * @param {string} source Script text.
 * @returns {{start: number, end: number, line: number, endLine: number, span: number[], original: string, replacement: string, operator: string}[]}
 */
function listShellMutants(source) {
	const mark = marks(source);
	const mutants = [];
	const lineAt = (offset) => source.slice(0, offset).split('\n').length;
	const add = (operator, start, end, replacement) => {
		const line = lineAt(start);
		const endLine = lineAt(Math.max(start, end - 1));
		const original = source.slice(start, end);
		mutants.push({
			start,
			end,
			line,
			endLine,
			span: [line, endLine],
			original,
			replacement,
			operator
		});
	};
	const each = (pattern, allowed, found) => {
		for (const match of source.matchAll(pattern))
			if (allowed.includes(mark[match.index])) found(match, match.index);
	};
	each(CONDITION, [CODE], (match, at) => {
		const [whole, word, space, negated] = match;
		add('negate', at, at + whole.length, negated ? `${word}${space}` : `${word}${space}! `);
	});
	each(COMPARISON, [CODE], (match, at) => {
		const before = source.slice(source.lastIndexOf('\n', at) + 1, at);
		if (/(?:^|[\s;&|(!])(?:\[\[?|test)\s/.test(before))
			add('comparison', at, at + match[1].length, SWAPS[match[1]]);
	});
	each(BRACKET, [CODE], (match, at) => {
		if (!FILE_TEST.test(match[1])) return;
		for (const answer of ['true', 'false']) add('file test', at, at + match[1].length, answer);
	});
	each(LOGIC, [CODE], (match, at) => add('logic', at, at + 2, match[0] === '&&' ? '||' : '&&'));
	each(GUARD, [CODE], (match, at) => add('guard', at, at + match[0].length, ''));
	each(STATUS, [CODE], (match, at) =>
		add('status', at, at + match[0].length, `${match[1]} ${match[2] === '0' ? 1 : 0}`)
	);
	each(JUMP, [CODE], (match, at) =>
		add('jump', at, at + match[0].length, match[1] === 'break' ? 'continue' : 'break')
	);
	each(DEFAULT, [CODE, DOUBLE], (match, at) => {
		const value = at + match[0].length - 1 - match[2].length;
		add('default', value, value + match[2].length, '');
	});
	each(STRICT, [CODE], (match, at) => {
		for (const relaxed of relaxations(match[1]))
			add('strictness', at, at + match[1].length, relaxed);
	});
	lineMutants(source, mark, add);
	return mutants.sort((left, right) => left.start - right.start || left.end - right.end);
}

module.exports = { listShellMutants, marks };
