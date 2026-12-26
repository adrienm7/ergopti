// tools/test/tools-codegen/fixes/gesture-emit-control-chars.test.cjs

/**
 * ==============================================================================
 * MODULE: Gesture Emit Control Character Regression
 * DESCRIPTION:
 * A line break in an emit row went through the three generators into an
 * unterminated Lua or AutoHotkey string.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const CATALOGUE = `${repoPath('{ergoptia.shared}')}/shortcuts/data/actions/actions.toml`;

// Each generator with its row, the file it must not write and its bad value.
const CASES = [
	[
		'actions/codegen-gesture-emit-actions-linux.cjs',
		'linux/_generated/gesture_emit_actions.lua',
		'emit_linux'
	],
	[
		'actions/codegen-gesture-emit-actions-hs.cjs',
		'macos/_generated/gesture_emit_actions.lua',
		'emit_hs_key'
	],
	[
		'actions/codegen-gesture-emit-actions.cjs',
		'windows/_generated/gesture_emit_actions.ahk',
		'emit_ahk_key'
	],
	[
		'actions/codegen-gesture-emit-actions.cjs',
		'windows/_generated/gesture_emit_actions.ahk',
		'emit_ahk'
	]
];

test('a control character in an emit row aborts generation (gesture-emit-control-chars)', (t) => {
	for (const [script, output, field] of CASES)
		for (const escape of ['\\n', '\\r', '\\u0000']) {
			const rel = `${repoPath('{tools}')}/codegen/${script}`;
			const tree = makeTree(t, [rel]);
			tree.write(CATALOGUE, `[sg_actions.copy]\n${field} = "a${escape}b"\n`);
			const run = tree.run(rel);
			assert.equal(run.status, 1, `${script} ${field} ${escape}: ${run.stdout}`);
			assert.match(run.stderr, /copy.*control character/);
			assert.ok(!tree.exists(`${repoPath('{ergoptia}')}/src/${output}`), `${script} wrote a file`);
		}
});
