// tools/test/mutation/tools/mutation/lanes-in-one-run.test.js

/**
 * ==============================================================================
 * MODULE: Two Lanes in One Run
 * DESCRIPTION:
 * A configuration with a Node target and a Lua target opens both lanes over the
 * same sandboxes. What one leaves beside them must not stop the other.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { openLuaLane } from '../../../../mutation/lua-lane.cjs';
import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { copyTree, repository } from '../mutation-lanes/lib/repository.js';

const DRIVER = repoPaths.rel('ergoptia.linux');
const UNIT = `${DRIVER}/tests/unit/test_nothing.lua`;
const FILES = {
	'sample/one.cjs': 'module.exports = 1;\n',
	'test-one.cjs': "if (require('./sample/one.cjs') !== 1) process.exit(1);\n",
	[`${DRIVER}/tests/run.lua`]: 'os.exit(0)\n',
	[UNIT]: '-- Nothing to assert.\n'
};

test(
	'the Lua lane measures after the Node lane did, on the same sandboxes',
	{ skip: process.platform === 'win32' && 'the lanes bound memory with ulimit' },
	async () => {
		const { base, source, dispose } = repository(FILES);
		try {
			const copy = copyTree(source, path.join(base, 'copy'));
			const entries = new Map();
			const shared = {
				files: Object.keys(FILES),
				roots: [copy],
				tests: () => true,
				each: async (items, job) => {
					for (const item of items) await job(item, 0);
				}
			};
			const cache = {
				get: (key) => entries.get(key),
				set: (key, value) => entries.set(key, value)
			};
			await openNodeLane({
				...shared,
				source,
				checks: [{ name: 'one', args: ['test-one.cjs'], script: 'test-one.cjs', seconds: 0 }],
				mutated: ['sample/one.cjs'],
				coverage: cache
			});
			const lua = await openLuaLane({ ...shared, driver: 'linux', repo: source, cache });
			assert.notEqual(lua.hashOf(UNIT), 'not measured');
		} finally {
			dispose();
		}
	}
);
