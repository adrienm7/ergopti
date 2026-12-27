// tools/mutation/ahk-includes.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Includes
 * DESCRIPTION:
 * Reads the #Include lines of an AutoHotkey v2 source and finds the file each one
 * names, as the interpreter does.
 *
 * FEATURES & RATIONALE:
 * 1. A source left out of a written runner stops the whole run, far from its
 *    cause: a form this cannot resolve stops here, with its line.
 * 2. « *i » includes are optional by design: one that names nothing is no fault.
 * 3. The directives are read from the tokens: one in a comment or in the text of
 *    a child script is none.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { tokenize } = require('./tokens.cjs');

const NAMES = /^include(?:again)?$/i;
const OPTIONAL = /^\*i[ \t]+/i;
const OUTSIDE = /^(?:<|[a-z]:|\/)/i;

/** The directives of a source: where each stands, its line and what follows its name. */
function directives(source) {
	const tokens = tokenize(source, 'ahk');
	return tokens.flatMap((token, index) => {
		const name = tokens[index + 1];
		if (token.text !== '#' || !NAMES.test(name?.text) || name.start !== token.end) return [];
		const lineStart = source.lastIndexOf('\n', token.start) + 1;
		if (!/^\uFEFF?[ \t]*$/.test(source.slice(lineStart, token.start))) return [];
		const [text] = /[^\r\n]*/.exec(source.slice(token.start));
		const rest = text.slice(name.end - token.start).replace(/[ \t]+;.*$/, '');
		const written = rest.replace(/^[ \t,]+/, '').trimEnd();
		return [
			{ start: token.start, end: token.start + text.length, line: token.line, text, written }
		];
	});
}

/** The path from tests/ a directive names, or null when only AutoHotkey could tell it. */
function named(from, base, written) {
	const target = written
		.replace(/^(["'])(.*)\1$/, '$2')
		.replace(/\\/g, '/')
		.replace(/%A_ScriptDir%/gi, '.');
	const [line, rest] = /^(%A_LineFile%)?(.*)$/i.exec(target).slice(1);
	if (rest.includes('%') || (!line && OUTSIDE.test(rest))) return null;
	if (line) return `${from}${rest}`;
	// A_ScriptDir is the folder of the runner, tests/ itself, whatever file includes.
	const anchored = /%A_ScriptDir%/i.test(written);
	return anchored ? target : path.posix.join(base, target);
}

/** One spelling per file: a path that leaves tests/ and comes back is the short one. */
function below(tests, target) {
	return path.relative(tests, path.resolve(tests, target)).split(path.sep).join('/');
}

/** What stands at a path: « file », « folder » or nothing. */
function kindOf(at) {
	const found = fs.statSync(at, { throwIfNoEntry: false });
	if (!found) return undefined;
	return found.isDirectory() ? 'folder' : 'file';
}

/**
 * Reads the includes of one source.
 * @param {string} source Its text.
 * @param {string} from Its path below tests/.
 * @param {string} tests The windows/tests folder, where the runner stands.
 * @returns {{start: number, end: number, file: string|undefined}[]} Each directive in
 *   order, with the file below tests/ it brings; none for one that sets the folder
 *   of the next ones, or an optional one that names nothing.
 * @throws {Error} For a form this cannot resolve, or a file that is not there.
 */
function readIncludes(source, from, tests) {
	let base = path.posix.dirname(from);
	return directives(source).map(({ start, end, line, text, written }) => {
		const optional = OPTIONAL.test(written);
		const found = named(from, base, written.replace(OPTIONAL, ''));
		const target = found === null ? null : below(tests, found);
		const kind = target === null ? undefined : kindOf(path.join(tests, target));
		if (kind === 'folder') base = target;
		if (kind === undefined && !optional) {
			const why = target === null ? 'only AutoHotkey can resolve it' : `${target} is not there`;
			throw new Error(`${from}:${line}: the written runner cannot follow « ${text} »: ${why}`);
		}
		return { start, end, file: kind === 'file' ? target : undefined };
	});
}

module.exports = { readIncludes };
