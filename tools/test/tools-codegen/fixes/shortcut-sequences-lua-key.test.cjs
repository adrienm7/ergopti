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

test('every signed key makes a loadable Lua table (shortcut-sequences-lua-key)', (t) => {
	const tree = makeTree(t, [
		SCRIPT,
		`${SHARED}/shortcuts/data`,
		`${SHARED}/tap_hold/data/shared_file.toml`
	]);
	const chords = json(CHORDS);
	chords.keys.push({ id: 'end', label: 'End' });
	tree.write(CHORDS, JSON.stringify(chords));
	const grammar = json(GRAMMAR);
	grammar.key_signs = { 1: '&', end: '>', period: '.' };
	tree.write(GRAMMAR, JSON.stringify(grammar));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const file = path.join(
		tree.root,
		repoPath('{shortcuts}'),
		'_generated/common/sequences/sequences_data.lua'
	);
	const lua = spawnSync(
		'luajit',
		['-e', 'local s = dofile(arg[1]).key_signs print(s["1"], s["end"], s.period)', '-', file],
		{ encoding: 'utf8', input: '' }
	);
	assert.equal(lua.status, 0, lua.stderr);
	assert.equal(lua.stdout, '&\t>\t.\n');
});
