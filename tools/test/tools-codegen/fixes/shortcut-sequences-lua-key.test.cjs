// tools/test/tools-codegen/fixes/shortcut-sequences-lua-key.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Lua Key Regression
 * DESCRIPTION:
 * A signed key whose id is no Lua name (a digit, a reserved word) was written
 * bare as a table key, which does not load.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-shortcut-sequences.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const GRAMMAR = `${SHARED}/shortcuts/data/shortcut_sequences.json`;
const CHORDS = `${SHARED}/shortcuts/data/actions/modifier_chords.json`;
const json = (rel) => JSON.parse(fs.readFileSync(path.join(REPO, rel), 'utf8'));

// The reserved words of the Lua 5.1 reference manual, plus LuaJIT's goto.
const RESERVED = (
	'and break do else elseif end false for function goto if in local nil not or ' +
	'repeat return then true until while'
).split(' ');

/** Generates the table for added keys and their signs, then reads each sign back. */
function signsOf(t, added, signs) {
	const tree = makeTree(t, [
		SCRIPT,
		`${SHARED}/shortcuts/data`,
		`${SHARED}/tap_hold/data/shared_file.toml`
	]);
	const chords = json(CHORDS);
	for (const id of added) chords.keys.push({ id, label: id });
	tree.write(CHORDS, JSON.stringify(chords));
	const grammar = json(GRAMMAR);
	grammar.key_signs = signs;
	tree.write(GRAMMAR, JSON.stringify(grammar));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const file = path.join(
		tree.root,
		repoPath('{shortcuts}'),
		'_generated/common/sequences/sequences_data.lua'
	);
	const chunk =
		'local s = dofile(arg[1]).key_signs for i = 2, #arg do io.write(s[arg[i]], "\\n") end';
	const lua = spawnSync('luajit', ['-e', chunk, '-', file, ...Object.keys(signs)], {
		encoding: 'utf8',
		input: ''
	});
	assert.equal(lua.status, 0, lua.stderr);
	return { read: lua.stdout.trim().split('\n'), text: fs.readFileSync(file, 'utf8') };
}

test('every signed key makes a loadable Lua table (shortcut-sequences-lua-key)', (t) => {
	const signs = { 1: '&', end: '>', period: '.' };
	assert.deepEqual(signsOf(t, ['end'], signs).read, ['&', '>', '.']);
});

test('a key named like any reserved word still makes a loadable table', (t) => {
	const signs = Object.fromEntries(RESERVED.map((id) => [id, `<${id}>`]));
	const { read, text } = signsOf(t, RESERVED, signs);
	assert.deepEqual(read, Object.values(signs));
	// LuaJIT accepts a bare « goto » key, Hammerspoon's Lua 5.4 does not.
	assert.match(text, /\["goto"\]/);
});
