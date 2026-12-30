// tools/test/mutation/tools/structure/plan-kept-files.test.js

/**
 * ==============================================================================
 * MODULE: The Files No Step Rewrites
 * DESCRIPTION:
 * Records, third-party code and the plan's own tools and tests name old paths on
 * purpose. A step that respelled them would change what they say, or make a test
 * pass on the answer it was meant to check.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { neverRewritten } from '../../../../audit/structure/plan.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { rel } = repoPaths;
const own = (...names) => rel('tools.test', 'mutation', 'tools', ...names);

test('the tests of the structure tools and their planted trees are kept as written', () => {
	for (const file of [
		own('structure', 'rules-map.test.js'),
		own('lib', 'structure-tree.cjs'),
		rel('tools.test', 'test-structure-repin.cjs'),
		rel('tools', 'audit', 'structure', 'rules.cjs')
	])
		assert.equal(neverRewritten(file), true, file);
});

test('the tests of other tools follow the files they name', () => {
	for (const file of [
		own('build', 'build-domain.test.js'),
		own('lib', 'load.cjs'),
		rel('tools.test', 'test-site-content.cjs')
	])
		assert.equal(neverRewritten(file), false, file);
});

test('a migration keeps its edits as written, and its rules follow the files they name', () => {
	const data = (name) => rel('docs', 'design', 'structure-plan', '2026-11', name);
	assert.deepEqual(
		[neverRewritten(data('edits.json')), neverRewritten(data('rules.json'))],
		[true, false]
	);
});
