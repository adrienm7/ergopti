// tools/test/mutation/tools/build/compact-lua-payload.test.js

/**
 * ==============================================================================
 * MODULE: Lua Payload Compactor Tests
 * DESCRIPTION:
 * The compaction rules on exact inputs and outputs, the walk of a staged tree
 * with its totals and kept times, and the command line's refusals.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { ExitError, fakeConsole, fakeProcess, load } = require('./lib/load-source.cjs');
const { tmpTree } = require('./lib/tmp-tree.cjs');

const NAME = 'release/compact-lua-payload.cjs';
const { compactLua, compactTree } = load(NAME).exports;

/** A temporary tree of files, removed when the test ends. */
const tree = (t, files) => tmpTree(t, 'compact-lua-', files);

/** Checks every [source, expected] pair. */
function compacts(pairs) {
	for (const [source, expected] of pairs)
		assert.equal(compactLua(source), expected, JSON.stringify(source));
}

test('indentation and repeated blanks are dropped, words stay apart', () => {
	compacts([
		['', ''],
		['  a  =\t 1  \n\t\tb = 2\n', 'a = 1\nb = 2\n'],
		['a\n\n\n  b', 'a\n\n\nb'],
		['   x', 'x'],
		['\n   x', '\nx'],
		['a \n', 'a\n'],
		['a  ', 'a'],
		['a\r\nb\r\n', 'a\nb\n'],
		['a\rb', 'a b'],
		['\r a', 'a'],
		['a - b[1] = t[#t] - -2', 'a - b[1] = t[#t] - -2'],
		['a[=x', 'a[=x']
	]);
});

test('a comment leaves only its line breaks', () => {
	compacts([
		['a = 1 -- note\nb', 'a = 1\nb'],
		['-- only', ''],
		['-- one\n-- two\nx', '\n\nx'],
		['  -- c\nx', '\nx'],
		['a--[[x]]b', 'a b'],
		['a--[[x]]', 'a'],
		['--[[x]] b', 'b'],
		['a\n--[[x]] b', 'a\nb'],
		['a\n--[[x]]b', 'a\nb'],
		['a --[[\n\n]] b', 'a\n\nb'],
		['a --[[1\n2]]b', 'a\nb'],
		['a--[==[ ]] \n ]=] ]==]b\nc', 'a\nb\nc'],
		['x --[=unclosed\ny', 'x\ny'],
		['a--[[ one ]] c --[[ two ]]d', 'a c d']
	]);
});

test('strings keep every character', () => {
	const kept = [
		'"  --  "',
		"'  --[[  '",
		'"a\\"  b"',
		"'a\\'  b'",
		'"a\\\n   b"',
		'"\\\\"  ..  "x"',
		"'a\\\n   b'",
		'[[\n  -- in\n  ]]',
		'[==[ ]] ]=]  ]==]'
	];
	compacts(kept.map((text) => [`x = ${text}`, `x = ${text.replace('  ..  ', ' .. ')}`]));
});

test('code between two long strings and a power stay code', () => {
	compacts([
		['a = [[x]]  -- c\nb = [[y]]', 'a = [[x]]\nb = [[y]]'],
		['x  =  2^8', 'x = 2^8']
	]);
});

test('a copyright or licence notice stays', () => {
	for (const note of [
		'-- Copyright 2024',
		'-- LICENSE: MIT',
		'-- licence',
		'-- SPDX-License-Identifier: X',
		'--spdx: y',
		'--[[\n  copyright\n  ]]'
	]) {
		compacts([
			[`  ${note}`, note],
			[`a   ${note}`, `a ${note}`]
		]);
	}
});

test('the interpreter line is kept as it is', () => {
	compacts([
		['#!/usr/bin/env  lua -- x\n  a = 1', '#!/usr/bin/env  lua -- x\na = 1'],
		['#!lua  -- c', '#!lua  -- c'],
		['n = #t -- c', 'n = #t']
	]);
});

test('an unterminated string or comment is refused with its line', () => {
	for (const [source, line] of [
		['"abc', 1],
		["a\nb\n'oops", 3],
		['"a\nb"', 1],
		['x\n--[[ never', 2],
		['--[==[ x ]]', 1],
		['\n\ns = [[ never', 3],
		['s = [=[ x ]]', 1]
	])
		assert.throws(() => compactLua(source), {
			message: `unterminated Lua string or comment at line ${line}`
		});
});

test('every Lua file outside vendor folders is compacted in place', (t) => {
	const root = tree(t, {
		'a.lua': '  é = 1 -- é\n',
		'deep/vendor.lua': '  b\n',
		'deep/vendor/v.lua': '  v\n',
		'vendor/w.lua': '  w\n',
		'c.txt': '  t\n'
	});
	fs.symlinkSync('c.txt', path.join(root, 'link.lua'));
	const old = new Date(1000000000000);
	const older = new Date(900000000000);
	fs.utimesSync(path.join(root, 'a.lua'), older, old);
	const total = compactTree(root);
	assert.deepEqual(total, {
		files: 2,
		before: Buffer.byteLength('  é = 1 -- é\n') + 4,
		after: Buffer.byteLength('é = 1\n') + 2
	});
	assert.equal(fs.statSync(path.join(root, 'a.lua')).mtime.getTime(), old.getTime());
	const read = (name) => fs.readFileSync(path.join(root, name), 'utf8');
	assert.equal(read('a.lua'), 'é = 1\n');
	assert.equal(read('deep/vendor.lua'), 'b\n');
	assert.equal(read('deep/vendor/v.lua'), '  v\n');
	assert.equal(read('vendor/w.lua'), '  w\n');
	assert.equal(read('c.txt'), '  t\n');
});

test('a broken file is named and a tree without Lua is refused', (t) => {
	const broken = tree(t, { 'x.lua': '"' });
	assert.throws(() => compactTree(broken), {
		message: `${path.join(broken, 'x.lua')}: unterminated Lua string or comment at line 1`
	});
	const empty = tree(t, { 'a.txt': '' });
	assert.throws(() => compactTree(empty), { message: `No Lua source below ${empty}` });
});

/** Runs the command line with a fake Git. */
function main(argv, git) {
	const calls = [];
	const written = [];
	const console = fakeConsole();
	const process = fakeProcess({ argv });
	process.stdout = { write: (text) => written.push(text) };
	const attempt = () =>
		load(NAME, {
			main: true,
			console,
			process,
			modules: {
				'node:child_process': {
					spawnSync: (...args) => {
						calls.push(args);
						return git;
					}
				}
			}
		});
	return { attempt, calls, console, written };
}

test('the command line takes one folder, or --print and one source', () => {
	for (const argv of [[], ['a', 'b'], ['--print'], ['a', 'b', 'c'], ['--print', 'a', 'b'], ['']]) {
		const run = main(argv, { status: 128, stdout: '' });
		assert.throws(run.attempt, (error) => error instanceof ExitError && error.code === 2);
		assert.deepEqual(run.console.errors, [
			'Usage: compact-lua-payload.cjs <staged-root> | --print <source.lua>'
		]);
		assert.deepEqual(run.calls, []);
	}
});

test('a tree with tracked files is left untouched', (t) => {
	const root = tree(t, { 'a.lua': '  a' });
	const run = main([root], { status: 0, stdout: 'a.lua\n' });
	assert.throws(run.attempt, { message: `Refusing to compact tracked sources: ${root}` });
	assert.deepEqual(run.calls, [
		['git', ['-C', root, 'ls-files', '--', '.'], { maxBuffer: 64 * 1024 * 1024, encoding: 'utf8' }]
	]);
	assert.equal(fs.readFileSync(path.join(root, 'a.lua'), 'utf8'), '  a');
});

test('an untracked or unversioned tree is compacted and reported', (t) => {
	for (const git of [
		{ status: 0, stdout: '' },
		{ status: 128, stdout: 'noise' }
	]) {
		const root = tree(t, { 'a.lua': '  a' });
		const run = main([root], git);
		run.attempt();
		assert.equal(fs.readFileSync(path.join(root, 'a.lua'), 'utf8'), 'a');
		assert.deepEqual(run.console.logs, ['[compact-lua-payload] 1 files, 3 -> 1 bytes']);
	}
});

test('--print writes what one source becomes and touches nothing', (t) => {
	const root = tree(t, { 'a.lua': '  a' });
	const run = main(['--print', path.join(root, 'a.lua')], { status: 0, stdout: 'a.lua\n' });
	run.attempt();
	assert.deepEqual(run.written, ['a']);
	assert.deepEqual(run.calls, []);
	assert.deepEqual(run.console.logs, []);
	assert.equal(fs.readFileSync(path.join(root, 'a.lua'), 'utf8'), '  a');
});
