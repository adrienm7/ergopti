// tools/test/test-driver-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Driver Mutation Tool Contract
 * DESCRIPTION:
 * Pins the mutants the driver mutation tool lists for Lua and AutoHotkey, and the rules
 * of a module's <name>.mutation.json.
 *
 * FEATURES & RATIONALE:
 * 1. A tokenizer that loses its place would silently list fewer mutants, and a
 *    module would then reach 100 % by testing less: each construct that could
 *    hide code (comments, long strings, escapes) is followed by code here.
 * 2. Every configuration of the repository is read, so a typo in one fails now
 *    rather than in the next mutation run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { gitPaths } = require('../lib/git-paths.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { CONFIG_SUFFIX, readConfig } = require('../mutation/config.cjs');
const { applyMutant, listMutants } = require('../mutation/mutants.cjs');

/** The mutated sources of one text, as « original -> replacement ». */
function swaps(source, language) {
	return listMutants(source, language).map(
		({ original, replacement }) => `${original} -> ${replacement}`
	);
}

const lua = [
	'-- a == b, "in a comment"',
	'--[==[ x < y ]==]',
	'local M = require("pkg.module")',
	'Logger.info(LOG, "wording")',
	'if a <= 2 and not b then',
	'\treturn a - 1',
	'end',
	'local t = { ["k\\""] = [[]], n = -3 }',
	't:run(true)',
	'return M'
].join('\n');
assert.deepEqual(swaps(lua, 'lua'), [
	'Logger.info(LOG, "wording") -> do end',
	'a <= 2 and not b -> true',
	'a <= 2 and not b -> false',
	'<= -> <',
	'<= -> >',
	'2 -> 3',
	'and -> or',
	'not -> ',
	'a - 1 -> nil',
	'- -> +',
	'1 -> 2',
	'"k\\"" -> ""',
	'[[]] -> "mutated"',
	'- -> ',
	'3 -> 4',
	't:run(true) -> do end',
	'true -> false',
	'M -> nil'
]);

const ahk = [
	'\uFEFF#Requires AutoHotkey v2.0',
	'; a = b',
	'/* 1 < 2',
	'*/',
	'^a::Send("x")',
	'F(A, B := 1) {',
	'\tif (A = B && !A) {',
	'\t\tSend("say `"hi`"") ; 3 > 4',
	'\t}',
	'\treturn A . "z"',
	'}'
].join('\n');
assert.deepEqual(swaps(ahk, 'ahk'), [
	'1 -> 2',
	'(A = B && !A) -> (true)',
	'(A = B && !A) -> (false)',
	'= -> !=',
	'&& -> ||',
	'! -> ',
	'Send("say `"hi`"") -> ',
	'"say `"hi`"" -> ""',
	'A . "z" -> ""',
	'"z" -> ""'
]);

const [first] = listMutants('return a == b\n', 'lua').filter(({ original }) => original === '==');
assert.equal(applyMutant('return a == b\n', first), 'return a ~= b\n');

const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-config-'));
try {
	const file = path.join(directory, `module${CONFIG_SUFFIX}`);
	const read = (value) => {
		fs.writeFileSync(file, JSON.stringify(value));
		return readConfig(file);
	};
	const target = { lane: 'linux', mutate: ['{ergoptia.shared}/tap_hold/**/*.lua', '!**/data/**'] };
	const [parsed] = read({ schema: 1, targets: [target] }).targets;
	const shared = `${rel('ergoptia.shared')}/tap_hold`;
	assert.equal(parsed.mutate(`${shared}/engine/a.lua`), true);
	assert.equal(parsed.mutate(`${shared}/data/a.lua`), false);
	assert.throws(() => read({ schema: 1, targets: [target], threshold: 90 }), /unknown key/);
	assert.throws(() => read({ schema: 1, targets: [{ ...target, lane: 'web' }] }), /unknown lane/);
	const equivalent = { file: 'a.lua', source: 'x', original: '1', replacement: '2', reason: 'no' };
	assert.throws(
		() => read({ schema: 1, targets: [target], equivalents: [equivalent] }),
		/explains nothing/
	);
} finally {
	fs.rmSync(directory, { recursive: true, force: true });
}

const configs = gitPaths(REPO_ROOT, ['ls-files', '-z']).filter((file) =>
	file.endsWith(CONFIG_SUFFIX)
);
for (const file of configs) readConfig(path.join(REPO_ROOT, file));

console.log(`[OK] driver mutation: operators pinned, ${configs.length} configuration(s) read.`);
