// tools/test/tools-codegen/a-g/architecture-driver-order.test.cjs

/**
 * ==============================================================================
 * MODULE: Architecture Diagram Driver Order
 * DESCRIPTION:
 * Drivers are listed in alphabetical order, capitals not ahead of the rest, so
 * the document does not depend on the order the folders are listed in.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/gen-architecture-diagram.cjs`;
const SRC = `${repoPath('{ergoptia}')}/src`;

test('a capitalized driver does not jump ahead of the alphabet', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	for (const name of ['Zed', 'alpha']) tree.write(`${SRC}/${name}/adapters/clock.lua`, '');

	const generator = require(path.join(tree.root, SCRIPT));

	assert.deepEqual(
		generator.DRIVERS.map((driver) => driver.name),
		['alpha', 'Zed']
	);
});
