// tools/test/tools-codegen/h-l/keystats-queries-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Keystats Named-Query Codegen Edge Tests
 * DESCRIPTION:
 * A block comment that never closes is refused like any other comment, and
 * loading the generator writes nothing into its repository.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { sandbox } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/metrics/codegen-keystats-queries.cjs');

test('an unclosed block comment in a body is refused', () => {
	assert.throws(() => codegen.parse('-- name: a.b\nSELECT 1 /*note;\n'), {
		name: 'SyntaxError',
		message: 'queries.sql:2: comments inside a.b would reach the SQL text.'
	});
});

test('loading the generator writes nothing', (t) => {
	const script = 'metrics/codegen-keystats-queries.cjs';
	const box = sandbox(t, [script], { [codegen.SOURCE]: '-- name: a.b\nSELECT 1;\n' });
	const module = box.abs(`${repoPath('{tools.codegen}')}/${script}`);
	const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(module)})`], {
		encoding: 'utf8'
	});
	assert.equal(loaded.status, 0, loaded.stderr);
	assert.equal(box.exists(codegen.LUA_OUTPUT), false);
	assert.equal(box.exists(codegen.AHK_OUTPUT), false);
});
