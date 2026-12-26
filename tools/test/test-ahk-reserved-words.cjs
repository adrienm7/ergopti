// tools/test/test-ahk-reserved-words.cjs

/**
 * ==============================================================================
 * MODULE: AHK Reserved Word Guard
 * DESCRIPTION:
 * Refuses an AutoHotkey variable named after a reserved word, such as
 * `for Case in Cases`.
 *
 * ROOT CAUSE ENCODED:
 * AutoHotkey v2 stops at load with « The following reserved word must not be
 * used as a variable name ». In a test file that ends the whole suite before
 * its first test, so on 2026-12-21 one loop variable named `Case` left dev with
 * no Windows unit result at all. An editing host without AutoHotkey reads the
 * line as ordinary, and only the Windows job can load it.
 *
 * FEATURES & RATIONALE:
 * 1. Names, not mentions: strings, comments, member names (`Row.Default`) and
 *    object keys are set aside, so only an assigned, enumerated or referenced
 *    variable counts.
 * 2. Self-tests on the shipped shape before it may pass a tree.
 *
 * USAGE:  node {tools.test}/test-ahk-reserved-words.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');

const WINDOWS = repoPaths.abs('ergoptia.windows');
// Each word was measured on v2.0.26 with /validate. The documentation also lists
// `class`, which the interpreter accepts as a local variable.
const RESERVED =
	'as|and|contains|false|in|is|isset|not|or|super|true|unset|break|case|catch|continue|else|' +
	'finally|for|global|goto|if|local|loop|return|static|switch|throw|try|until|while';
const SHAPES = [
	// for X in ..., for K, X in ...
	new RegExp(`^\\s*for\\s+(?:\\w*\\s*,\\s*)?(${RESERVED})\\s*(?:,|\\s+in\\b)`, 'i'),
	// X := ..., X .= ... as a statement or after a comma or an opening parenthesis
	new RegExp(`(?:^|[,(])\\s*(?:(?:global|local|static)\\s+)?(${RESERVED})\\s*(?:[.+]|)=(?!=)`, 'i'),
	new RegExp(`(?:^|[,(])\\s*(?:(?:global|local|static)\\s+)?(${RESERVED})\\s*:=`, 'i'),
	// &X, a reference to the variable
	new RegExp(`(?:^|[,(])\\s*&(${RESERVED})\\b`, 'i')
];

/**
 * The reserved words a source uses as variables.
 * @param {string} source AutoHotkey source.
 * @returns {{line: number, word: string}[]}
 */
function findings(source) {
	const found = [];
	let block = false;
	source.split('\n').forEach((raw, index) => {
		if (/^\s*\/\*/.test(raw)) block = true;
		if (block) {
			if (raw.includes('*/')) block = false;
			return;
		}
		const code = raw.replace(/"(?:`.|[^"`])*"|'(?:`.|[^'`])*'/g, '""').replace(/(^|\s);.*$/, '$1');
		for (const shape of SHAPES) {
			const match = shape.exec(code);
			if (match) {
				found.push({ line: index + 1, word: match[1] });
				return;
			}
		}
	});
	return found;
}

const REFUSED = [
	'\tfor Case in [Map("code", 1)] {',
	'for Name, Loop in Rows',
	'Switch := 1',
	'\tlocal Loop := 0',
	'Read(&Return)'
];
const ACCEPTED = [
	'for Vector in Cases {',
	'\tcase "a": Text := 1',
	'Row.Case := 1',
	'Options := {case: 1, loop: 2}',
	'; for Case in Cases',
	'Text := "for Case in Cases, Case := 1"',
	'else Value := 1',
	'if (Value == true)',
	'StrictCase := 1',
	'Class := 1',
	'return Value := 1'
];
for (const line of REFUSED)
	if (findings(line).length !== 1) throw new Error(`self-test: not refused: ${line}`);
for (const line of ACCEPTED)
	if (findings(line).length !== 0) throw new Error(`self-test: refused: ${line}`);

const files = filesUnder(WINDOWS, (name) => name === 'vendor')
	.filter((file) => file.endsWith('.ahk'))
	.map((file) => path.relative(WINDOWS, file));
if (files.length < 500) throw new Error(`only ${files.length} AutoHotkey files found`);
let failures = 0;
for (const name of files) {
	for (const { line, word } of findings(fs.readFileSync(path.join(WINDOWS, name), 'utf8'))) {
		failures += 1;
		console.error(
			`[ERROR] ${repoPaths.rel('ergoptia.windows')}/${name}:${line}: '${word}' is a reserved word; AutoHotkey refuses to load it as a variable`
		);
	}
}
if (failures > 0) process.exit(1);
console.log(`[OK] ${files.length} AutoHotkey files name no variable after a reserved word`);
