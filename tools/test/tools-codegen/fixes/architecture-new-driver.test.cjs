// tools/test/tools-codegen/fixes/architecture-new-driver.test.cjs

/**
 * ==============================================================================
 * MODULE: Architecture Diagram New Driver Regression
 * DESCRIPTION:
 * A driver folder the path manifest does not name was looked up outside the
 * source folder, so the generator crashed instead of drawing it.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/gen-architecture-diagram.cjs`;

test('a new driver folder is drawn without an edit (architecture-new-driver)', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(`${repoPath('{ergoptia}')}/src/freebsd/keyboard/adapters/clock.lua`, '');
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const doc = tree.read(`${repoPath('{ergoptia.docs}')}/_generated/architecture.md`);
	assert.match(doc, /subgraph FREEBSD_Adapters\["Freebsd Adapters — freebsd\/adapters\/"\]/);
	assert.match(doc, /FREEBSD_clock\["Clock\.lua"\]/);
	const gen = require(path.join(tree.root, SCRIPT));
	assert.equal(gen.DRIVERS[0].root, path.join(tree.root, `${repoPath('{ergoptia}')}/src/freebsd`));
});
