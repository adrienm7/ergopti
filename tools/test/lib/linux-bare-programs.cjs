// tools/test/lib/linux-bare-programs.cjs

/**
 * ==============================================================================
 * MODULE: Bare Program Names in the Linux Lua Sources
 * DESCRIPTION:
 * test-absolute-command-paths.cjs follows a list of process calls. A command
 * kept in a constant or a table, handed to a local wrapper, or started through
 * libuv directly never reached that list, and a program outside its vocabulary
 * passed even when it did: the driver checked the trusted secret-tool, xinput,
 * nmcli or gsettings and then ran the one the user's PATH held. These rules
 * read the literal itself, wherever it goes.
 *
 * RULES, on every string outside a log, an error or a refusal text:
 * 1. a shell text names no program bare. A program is any name the driver asks
 *    its resolver about, so the vocabulary grows with the driver, plus the
 *    gate's own list. A text counts as shell when it holds shell syntax or an
 *    option, sits in a `command`, `tool` or `script` field, is given to a
 *    process call, or is one program name followed by a space;
 * 2. a direct libuv spawn is given no literal name: only the owned process
 *    adapter resolves one;
 * 3. an argument list later joined into a command does not start with one.
 * ==============================================================================
 */

'use strict';

const RESOLVER_CALLS = new Set(['has_command', 'path', 'resolve', 'has', 'available']);
const RESOLVER_OWNERS = /^(?:SystemCommands|Shell|ShellRunner|Runner|Owned|deps)$/;
const MESSAGE_CALLS = new Set([
	'abort',
	'assert',
	'callback',
	'done',
	'error',
	'finish',
	'refuse',
	'reject',
	'report_refusal',
	'stop',
	'unknown'
]);
const PROCESS_CALLS = new Set([
	'_run',
	'checked_json',
	'exec',
	'exec_checked',
	'exec_line',
	'exec_stdin',
	'execute',
	'popen',
	'query',
	'run',
	'run_background',
	'succeeded'
]);
const LIBUV = new Set(['uv', 'luv', 'native', 'Native', 'port']);
const COMMAND_FIELDS = new Set(['command', 'tool', 'script']);
const PROGRAM_NAME = /^[A-Za-z0-9][\w.+-]*$/;
const SHELL_SYNTAX =
	/(?:^|\s)--?[A-Za-z]|\d>|>\s*\/dev\/|\$\(|"\$|\|\s|&&|;\s|^\s*[A-Z_]+=\S+\s+\S/;

/** The dotted name whose last part is the token at `k`, as its parts. */
function dottedName(tokens, k) {
	const parts = [];
	// `Logger[level](…)`: the indexed table names the call.
	if (tokens[k]?.value === ']') while (k > 0 && tokens[k--].value !== '[');
	for (let at = k; tokens[at]?.type === 'name'; at -= 2) {
		parts.unshift(tokens[at].value);
		if (tokens[at - 1]?.value !== '.' && tokens[at - 1]?.value !== ':') break;
	}
	return parts;
}

/**
 * The program names the sources ask the trusted resolver about.
 * @param {Iterable<object[]>} sources Token lists.
 * @returns {Set<string>}
 */
function programVocabulary(sources) {
	const names = new Set();
	for (const tokens of sources)
		for (let k = 0; k + 2 < tokens.length; k++) {
			if (tokens[k].type === 'string')
				for (const mark of tokens[k].value.matchAll(/@\{([\w.+-]+)\}/g))
					if (PROGRAM_NAME.test(mark[1])) names.add(mark[1]);
			if (tokens[k].type !== 'name' || !RESOLVER_CALLS.has(tokens[k].value)) continue;
			if (tokens[k + 1].value !== '(' || tokens[k + 2].type !== 'string') continue;
			const owner = dottedName(tokens, k).slice(-2, -1)[0];
			const required = tokens[k - 2]?.value === ')';
			if (!required && owner !== undefined && !RESOLVER_OWNERS.test(owner)) continue;
			if (PROGRAM_NAME.test(tokens[k + 2].value)) names.add(tokens[k + 2].value);
		}
	return names;
}

/** Whether a call says something to a person or a log instead of running it. */
function isMessageCall(parts) {
	return parts[0] === 'Logger' || MESSAGE_CALLS.has(parts[parts.length - 1]);
}

/** Whether the string at `k` is the reason of `return nil, "…"`. */
function isRefusalText(tokens, k) {
	if (tokens[k - 1]?.value !== ',') return false;
	const before = tokens[k - 2];
	return before?.value === 'nil' || before?.value === 'false' || before?.value === '';
}

/** Whether the text at `k` is run by a shell. */
function isShellText(tokens, k, calls) {
	const text = tokens[k].value;
	if (SHELL_SYNTAX.test(text) || /^\s*[\w.+-]+ $/.test(text)) return true;
	if (tokens[k - 1]?.value === '=' && COMMAND_FIELDS.has(tokens[k - 2]?.value)) return true;
	const call = calls[calls.length - 1];
	return call !== undefined && PROCESS_CALLS.has(call[call.length - 1]);
}

/** Whether the string at `k` is the program of a direct libuv spawn. */
function isSpawnedByLibuv(tokens, k, calls) {
	const call = calls[calls.length - 1];
	if (tokens[k - 1]?.value === '(')
		return call?.[call.length - 1] === 'spawn' && LIBUV.has(call[call.length - 2]);
	return (
		tokens[k - 1]?.value === ',' &&
		tokens[k - 2]?.type === 'name' &&
		tokens[k - 2].value === 'spawn' &&
		tokens[k - 3]?.value === '.'
	);
}

/** Whether the string at `k` opens an argument list the file joins with spaces. */
function opensJoinedCommand(tokens, k) {
	if (tokens[k - 1]?.value !== '{' || tokens[k - 2]?.value !== '=') return false;
	const list = tokens[k - 3]?.value;
	return tokens.some(
		(token, at) =>
			token.value === 'concat' &&
			tokens[at + 1]?.value === '(' &&
			tokens[at + 2]?.value === list &&
			tokens[at + 4]?.value === ' '
	);
}

/**
 * What precedes the string at `k` in its concatenation, so its first word is
 * read where it stands: the literal before it, or a value (`openssl .. " enc"`).
 */
function leadIn(tokens, k) {
	if (tokens[k - 1]?.value !== '..') return '';
	return tokens[k - 2]?.type === 'string' ? tokens[k - 2].value : '${VALUE}';
}

/** The bare programs of a text that is one program name. */
function lonePrograms(tokens, k, calls, isProgram) {
	const token = tokens[k];
	const started =
		isSpawnedByLibuv(tokens, k, calls) || (isProgram(token.value) && opensJoinedCommand(tokens, k));
	return started ? [{ token, offset: 0, word: token.value }] : [];
}

/** The bare programs of a longer text, when a shell runs it. */
function shellPrograms(tokens, k, calls, commandWords, isProgram) {
	const token = tokens[k];
	// A C declaration names functions, not programs.
	if (/__asm__/.test(token.value) || !isShellText(tokens, k, calls)) return [];
	const lead = leadIn(tokens, k);
	return commandWords(lead + token.value)
		.filter(({ word, offset }) => offset >= lead.length && isProgram(word))
		.map(({ word, offset }) => ({ token, offset: offset - lead.length, word }));
}

/**
 * The programs one Linux Lua source starts by a bare name.
 * @param {object[]} tokens The file's tokens, comments dropped.
 * @param {(text: string) => {word: string, offset: number}[]} commandWords The
 *   shell reader of the gate: the words in command position of a text.
 * @param {(name: string) => boolean} isProgram Whether a word names a program.
 * @returns {{token: object, offset: number, word: string}[]}
 */
function bareProgramUses(tokens, commandWords, isProgram) {
	const uses = [];
	const calls = [];
	for (let k = 0; k < tokens.length; k++) {
		const token = tokens[k];
		if (token.type === 'punct' && token.value === '(') calls.push(dottedName(tokens, k - 1));
		else if (token.type === 'punct' && token.value === ')') calls.pop();
		if (token.type !== 'string' || calls.some(isMessageCall) || isRefusalText(tokens, k)) continue;
		uses.push(
			...(PROGRAM_NAME.test(token.value)
				? lonePrograms(tokens, k, calls, isProgram)
				: shellPrograms(tokens, k, calls, commandWords, isProgram))
		);
	}
	return uses;
}

module.exports = { programVocabulary, bareProgramUses };
