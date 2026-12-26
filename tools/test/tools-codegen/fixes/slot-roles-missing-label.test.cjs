// tools/test/tools-codegen/fixes/slot-roles-missing-label.test.cjs

/**
 * ==============================================================================
 * MODULE: Slot Role Missing Label Regression
 * DESCRIPTION:
 * A Windows role whose native modifier had no label in modifier_chords.json was
 * written as the text "undefined".
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-slot-roles.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const GENERATED = `${repoPath('{shortcuts}')}/_generated/common`;
const DATA = `${SHARED}/shortcuts/data/actions`;
const json = (rel) => JSON.parse(fs.readFileSync(path.join(REPO, rel), 'utf8'));

/** Runs the generator over the real data changed by `edit`; nothing may be written. */
function refused(t, edit, message) {
	const tree = makeTree(t, [SCRIPT, DATA]);
	const chords = json(`${DATA}/modifier_chords.json`);
	edit(chords);
	tree.write(`${DATA}/modifier_chords.json`, JSON.stringify(chords));
	tree.write(`${GENERATED}/.keep`, '');
	tree.write(`${repoPath('{ergoptia.windows}')}/_generated/.keep`, '');
	const run = tree.run(SCRIPT);
	assert.notEqual(run.status, 0, run.stdout);
	assert.match(run.stderr, message);
	assert.ok(!tree.exists(`${GENERATED}/slot_roles_data.lua`));
	assert.ok(!tree.exists(`${repoPath('{ergoptia.windows}')}/_generated/slot_roles.ahk`));
}

test('a native modifier without a label aborts generation (slot-roles-label)', (t) => {
	refused(
		t,
		(chords) => delete chords.platforms.windows.modifiers[0].label,
		/windows modifier "[a-z_]+" has no label/
	);
	refused(
		t,
		(chords) => chords.platforms.windows.modifiers.shift(),
		/windows modifier "[a-z_]+" has no label/
	);
});

test('a chord key without a label aborts generation (slot-roles-label)', (t) => {
	refused(t, (chords) => delete chords.keys[0].label, /AutoHotkey string: undefined/);
});
