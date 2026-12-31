// tools/test/mutation/tools/build/module_roots_order.test.js

/**
 * ==============================================================================
 * MODULE: Order Of The Module Roots Tests
 * DESCRIPTION:
 * Asks build-module-roots.cjs ({tools.build}) for the table of two mounts that share one
 * destination: the first one declared is the first one a driver looks in.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Roots from '../../../../build/build-module-roots.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

test('two mounts of one destination keep the order they are declared in', () => {
	const to = `${repoPaths.rel(Roots.ROOTS.linux)}/feature`;
	const from = ['build', 'lib'].map((name) => [repoPaths.rel('tools', name)]);
	const { linux } = Roots.moduleRoots(from.map((sources) => ({ to, from: sources })));
	assert.deepEqual(
		linux.map(({ sources }) => sources),
		from
	);
});
