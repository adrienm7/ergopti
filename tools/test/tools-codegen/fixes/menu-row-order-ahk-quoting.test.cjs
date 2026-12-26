// tools/test/tools-codegen/fixes/menu-row-order-ahk-quoting.test.cjs

/**
 * ==============================================================================
 * MODULE: Menu Row Order AutoHotkey Quoting Regression
 * DESCRIPTION:
 * The Windows table was quoted as JSON, whose backslash escapes AutoHotkey v2
 * reads as two characters: its escape is the backtick.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/menu/codegen-menu-row-order.cjs`;

test('names are quoted the AutoHotkey way (menu-row-order-ahk-quoting)', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(
		`${repoPath('{ergoptia.shared}')}/menu/data/row_order.json`,
		JSON.stringify({ rules: { 'a"b': { order: ['c\\d', 'e`f', 'g\nh\r\ti', 'j ;k'] } } })
	);
	tree.write(`${repoPath('{ergoptia.windows}')}/_generated/.keep`, '');
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const ahk = tree.read(`${repoPath('{ergoptia.windows}')}/_generated/menu_row_order.ahk`);
	assert.ok(ahk.includes('\t"a`"b", ["c\\d", "e``f", "g`nh`r`ti", "j `;k"]\n'), ahk);
});
