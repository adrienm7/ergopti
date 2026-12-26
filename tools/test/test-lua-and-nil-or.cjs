// tools/test/test-lua-and-nil-or.cjs

/**
 * ==============================================================================
 * MODULE: Lua « and nil or » Guard
 * DESCRIPTION:
 * Lua has no ternary, and `ok and nil or reason` is not one: `ok and nil` is
 * nil, so the `or` always answers `reason`. `stopping and false or reject()`
 * always calls reject() for the same reason.
 *
 * ROOT CAUSE ENCODED:
 * Eighteen places wrote it to give an error only on failure, and gave it on
 * every success: a passed field check printed « fifo_cleanup=pass:left_behind »
 * in the line a user pastes back. Nothing raises, and a caller that reads the
 * success flag first never notices.
 *
 * SCOPE: the Lua the products and the tools run. The tests are left out, as in
 * the gsub guard: about fifty of their doubles still hold the form.
 * The tokens are read, not the lines, so a form split over lines is seen and a
 * comment or a string that quotes it is not.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT } = require('../lib/paths.cjs');
const { scriptTokens } = require('../lib/drivers/script-source.cjs');

const FALSY = new Set(['nil', 'false']);
const TEST_PATH = /(^|\/)tests?\//;

/** Whether the token at `at` is the Lua word `word`, not a string that spells it. */
const isWord = (tokens, at, word) => tokens[at]?.kind === 'identifier' && tokens[at].value === word;

/**
 * Finds every `and nil or` / `and false or`, the value in parentheses or not.
 * @param {string} source Lua source.
 * @returns {{line: number, value: string}[]} One entry per place.
 */
function falsyTernaries(source) {
	const tokens = scriptTokens(source, '.lua');
	const found = [];
	for (let at = 0; at < tokens.length; at++) {
		if (!isWord(tokens, at, 'and')) continue;
		let value = at + 1;
		while (tokens[value]?.value === '(' && tokens[value].kind === 'symbol') value++;
		const depth = value - at - 1;
		if (tokens[value]?.kind !== 'identifier' || !FALSY.has(tokens[value].value)) continue;
		let after = value + 1;
		while (after - value - 1 < depth && tokens[after]?.value === ')') after++;
		if (after - value - 1 !== depth || !isWord(tokens, after, 'or')) continue;
		found.push({
			line: source.slice(0, tokens[at].start).split('\n').length,
			value: tokens[value].value
		});
	}
	return found;
}

// Each sample with the line of every place it must report.
const samples = [
	['done(ok, ok and nil or reason)', [1]],
	['return stopping and false or reject("late")', [1]],
	['done(ok,\n\tok and nil\n\t\tor reason)', [2]],
	['local e = ok\n\tand\n\tnil -- a success has none\n\tor reason', [2]],
	['return ok and (nil) or reason', [1]],
	['return a and nil or b, c and false or d', [1, 1]],
	['-- `ok and nil or reason` always gives reason', []],
	['--[[ ok and nil\n or reason ]]', []],
	['return "ok and nil or reason"', []],
	['return [[ok and false or reason]]', []],
	['return ok and "nil" or reason', []],
	['return not ok and reason or nil', []],
	['return ok and nil', []],
	['return (ok and nil_value or reason)', []],
	['if not ok then reason = "late" end', []]
];
for (const [source, lines] of samples) {
	assert.deepEqual(
		falsyTernaries(source).map(({ line }) => line),
		lines,
		source
	);
}

const files = execFileSync('git', ['ls-files', '-z', '--', '*.lua'], {
	cwd: REPO_ROOT,
	encoding: 'utf8',
	maxBuffer: 64 * 1024 * 1024
})
	.split('\0')
	.filter((file) => file && !TEST_PATH.test(file) && fs.existsSync(path.join(REPO_ROOT, file)));
assert.ok(files.length >= 200, `scanned only ${files.length} Lua file(s): the selection is broken`);

const errors = files.flatMap((file) =>
	falsyTernaries(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8')).map(
		({ line, value }) =>
			`${file}:${line}: \`x and ${value} or y\` always gives y, because \`x and ${value}\` is never ` +
			'true. Write an if: `local reason = nil; if not ok then reason = y end`, or return from ' +
			'each branch.'
	)
);
if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] Lua « and nil or » is not a ternary:\x1b[0m');
	for (const error of errors) console.error('    - ' + error);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] no \`and nil or\` nor \`and false or\` in ${files.length} Lua file(s).\x1b[0m`
);
