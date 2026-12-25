// tools/test/tools-codegen/t-z/window-titles-2.test.cjs

/**
 * ==============================================================================
 * MODULE: Window Titles Generator Behaviour
 * DESCRIPTION:
 * The generated title composers must behave identically on every host, keep
 * policy data as data (escaping), and refuse any declaration or translation
 * that would ship a broken caption. The Lua twin is executed with LuaJIT.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const generator = require('../../../codegen/menu/codegen-window-titles.cjs');
const { makeTree, runLua } = require('../helpers/script-tree-theme.cjs');
const { POLICY } = require('../helpers/window-titles-fixture.cjs');

test('requiring the generator writes nothing', (t) => {
	const tree = makeTree(t, {
		copy: [
			`${repoPath('{tools.codegen}')}/menu/codegen-window-titles.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			`${repoPath('{tools.lib}')}/product/products.cjs`,
			'manifest/paths.json',
			'manifest/products.json'
		],
		files: { [generator.SOURCE]: { window_title: POLICY, apps: {} } }
	});
	require(
		require('node:path').join(
			tree.root,
			`${repoPath('{tools.codegen}')}/menu/codegen-window-titles.cjs`
		)
	);
	assert.equal(tree.exists(generator.LUA_OUTPUT), false);
});
