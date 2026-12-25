// tools/test/tools-codegen/m-s/shortcut-sequences-reserved.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Reserved Words
 * DESCRIPTION:
 * A signed key named like any Lua reserved word cannot be a bare table key; the
 * generated table must load and give back the sign of every one of them.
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

const SCRIPT = `${repoPath('{tools.codegen}')}/codegen-shortcut-sequences.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const GRAMMAR = `${SHARED}/shortcuts/data/shortcut_sequences.json`;
const CHORDS = `${SHARED}/shortcuts/data/actions/modifier_chords.json`;
const json = (rel) => JSON.parse(fs.readFileSync(path.join(REPO, rel), 'utf8'));

// The reserved words of the Lua 5.1 reference manual, plus LuaJIT's goto.
const RESERVED = (
	'and break do else elseif end false for function goto if in local nil not or ' +
	'repeat return then true until while'
).split(' ');

test('a key named like any reserved word still makes a loadable table', (t) => {
	const tree = makeTree(t, [
		SCRIPT,
		`${SHARED}/shortcuts/data`,
		`${SHARED}/tap_hold/data/shared_file.toml`
	]);
	const chords = json(CHORDS);
	for (const id of RESERVED) chords.keys.push({ id, label: id });
	tree.write(CHORDS, JSON.stringify(chords));
	const grammar = json(GRAMMAR);
	grammar.key_signs = Object.fromEntries(RESERVED.map((id) => [id, `<${id}>`]));
	tree.write(GRAMMAR, JSON.stringify(grammar));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const file = path.join(tree.root, SHARED, 'shortcuts/engine/sequences/sequences_data.lua');
	const chunk =
		'local s = dofile(arg[1]).key_signs for i = 2, #arg do io.write(s[arg[i]], "\\n") end';
	const lua = spawnSync('luajit', ['-e', chunk, '-', file, ...RESERVED], {
		encoding: 'utf8',
		input: ''
	});
	assert.equal(lua.status, 0, lua.stderr);
	// LuaJIT accepts a bare « goto » key, Hammerspoon's Lua 5.4 does not.
	assert.match(fs.readFileSync(file, 'utf8'), /\["goto"\]/);
	assert.deepEqual(
		lua.stdout.trim().split('\n'),
		RESERVED.map((id) => `<${id}>`)
	);
});
