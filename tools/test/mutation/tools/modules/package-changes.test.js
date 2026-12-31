// tools/test/mutation/tools/modules/package-changes.test.js

/**
 * ==============================================================================
 * MODULE: Package Changes Tests
 * DESCRIPTION:
 * A move that prepares no edit changes no file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { fakeFs, load, tool } from '../lib/load-source.js';

test('a move without an edit reads and writes nothing', () => {
	const files = fakeFs();
	const { applyChanges, refuseStaleChanges } = load(tool('lib', 'modules', 'package-changes.cjs'), {
		fakes: { fs: files }
	}).exports;
	refuseStaleChanges({ dir: 'invented' }, []);
	assert.deepEqual(applyChanges({ dir: 'invented' }), []);
	assert.deepEqual([files.log, files.reads], [[], []]);
});
