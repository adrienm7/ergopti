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
import harness from '../lib/metrics-measure.cjs';

const { runMeasure } = harness;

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
	await runMeasure(t, {
		seen,
		page,
		execFileSync: (command, args) => {
			seen.data = args.at(-1).slice('--out='.length);
			fs.rmSync(seen.data, { recursive: true });
		}
	});
	assert.deepEqual(seen.errors, []);
	assert.equal(seen.closed, 1);
});
