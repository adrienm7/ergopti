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
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { isolatedGitEnv } from '../../../lib/isolated-git-env.cjs';
import { openLuaLane } from '../../../../mutation/lua-lane.cjs';
import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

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
		const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-two-lanes-'));
		try {
			const source = path.join(base, 'real');
			const copy = path.join(base, 'copy');
			for (const [file, text] of Object.entries(FILES)) {
				fs.mkdirSync(path.dirname(path.join(source, file)), { recursive: true });
				fs.writeFileSync(path.join(source, file), text);
			}
			const git = (...args) =>
				execFileSync('git', args, { cwd: source, env: isolatedGitEnv(), stdio: 'ignore' });
			git('init', '-q');
			git('add', '-A');
			git('-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-q', '-m', 'sample');
			fs.cpSync(source, copy, {
				recursive: true,
				filter: (name) => path.basename(name) !== '.git'
			});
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
			fs.rmSync(base, { recursive: true, force: true });
		}
	}
);
