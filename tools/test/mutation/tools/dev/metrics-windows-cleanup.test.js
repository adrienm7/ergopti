// tools/test/mutation/tools/dev/metrics-windows-cleanup.test.js

/**
 * ==============================================================================
 * MODULE: Metrics Windows Cleanup Test
 * DESCRIPTION:
 * bench/metrics-windows.cjs ends cleanly when the folder of its generated data
 * was cleared under it, as a cleaner of the temporary folder does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load, fakeProcess, until } = loader;

test('a data folder cleared during the measure does not fail it at the end', async (t) => {
	const seen = { closed: 0, errors: [] };
	const page = {
		on: () => {},
		addInitScript: async () => {},
		goto: async () => {},
		waitForFunction: async () => {},
		waitForTimeout: async () => {},
		evaluate: async () => ({ first: 10, longest: 5, elements: 3 })
	};
	const context = { newPage: async () => page, close: async () => {} };
	const browser = { newContext: async () => context, close: async () => seen.closed++ };
	const stubs = {
		'node:child_process': {
			execFileSync: (command, args) => {
				seen.data = args.at(-1).slice('--out='.length);
				fs.rmSync(seen.data, { recursive: true });
			}
		},
		playwright: { chromium: { launch: async () => browser } }
	};
	const originalArgv = process.argv;
	// cli-option reads the real command line.
	process.argv = ['node', 'measure', '--runs=0'];
	t.after(() => (process.argv = originalArgv));
	load('bench/metrics-windows.cjs', {
		stubs,
		process: fakeProcess({ argv: process.argv, env: {} }),
		globals: { console: { log: () => {}, error: (error) => seen.errors.push(error) } }
	});
	await until(() => seen.errors.length > 0 || seen.closed === 1);
	await new Promise((resolve) => setImmediate(resolve));
	assert.deepEqual(seen.errors, []);
	assert.equal(seen.closed, 1);
});
