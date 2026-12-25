// tools/test/tools-codegen/a-g/exe-version-info.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Exe Version Resource Codegen Behaviour Tests
 * DESCRIPTION:
 * The script only places what windows-exe-version-info renders, so a copy runs
 * against a double of that module: the path written and the parents created.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-exe-version-info.cjs`;

test('writes the rendered include at its declared path, creating folders', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(
		`${repoPath('{tools.ci}')}/windows/windows-exe-version-info.cjs`,
		"exports.INCLUDE = 'deep/new/version.ahk';\nexports.renderInclude = () => '\\uFEFF; é\\n';\n"
	);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, '[OK] wrote deep/new/version.ahk\n');
	assert.equal(tree.read('deep/new/version.ahk'), '﻿; é\n');
});
