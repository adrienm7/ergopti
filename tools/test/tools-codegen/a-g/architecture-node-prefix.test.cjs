// tools/test/tools-codegen/a-g/architecture-node-prefix.test.cjs

/**
 * ==============================================================================
 * MODULE: Architecture Diagram, Node Identifiers
 * DESCRIPTION:
 * A driver folder whose name holds punctuation still gets Mermaid identifiers
 * made of letters and digits only.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/gen-architecture-diagram.cjs`;

test('a hyphenated driver name gives identifiers without punctuation', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(`${repoPath('{ergoptia}')}/src/free-bsd/keyboard/adapters/clock.lua`, '');
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const doc = tree.read(`${repoPath('{ergoptia.docs}')}/_generated/architecture.md`);
	assert.match(doc, /subgraph FREEBSD_Adapters\[/);
	assert.match(doc, /FREEBSD_clock\["Clock\.lua"\]/);
});
