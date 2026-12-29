// tools/test/mutation/tools/mutation-ahk/compose.test.js

/**
 * ==============================================================================
 * MODULE: How Much One Process Judges
 * DESCRIPTION:
 * The limits of a process, in mutants and in test time, met to the unit.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { composeBatches } from '../../../../mutation/ahk-compose.cjs';

const FULL_MS = 300000;
const jobs = (count) => Array.from({ length: count }, (_, index) => index);
const sizes = (batches) => batches.map(({ length }) => length);

test('a process takes 250 mutants', () => {
	const free = () => ({ trial: 0, run: 0 });
	assert.deepEqual(sizes(composeBatches(jobs(251), () => ['a'], free)), [250, 1]);
	assert.deepEqual(
		composeBatches([], () => ['a'], free),
		[],
		'none for no mutant'
	);
});

test('a process takes five minutes of tries, or of runs, and no more', () => {
	// Each mutant meets a test of its own.
	const share = (trial, run) =>
		sizes(
			composeBatches(
				jobs(4),
				(job) => [job],
				() => ({ trial, run })
			)
		);
	assert.deepEqual(share(FULL_MS / 2, 0), [2, 2]);
	assert.deepEqual(share(FULL_MS / 2 + 1, 0), [1, 1, 1, 1]);
	assert.deepEqual(share(FULL_MS / 3, 0), [3, 1]);
	assert.deepEqual(share(0, FULL_MS / 2), [2, 2]);
	assert.deepEqual(share(0, FULL_MS / 2 + 1), [1, 1, 1, 1]);
	assert.deepEqual(share(0, FULL_MS / 3), [3, 1]);
	const costs = (...runs) =>
		sizes(
			composeBatches(
				jobs(runs.length),
				(job) => [job],
				(job) => ({ trial: 0, run: runs[job] })
			)
		);
	assert.deepEqual(costs(FULL_MS - 1, 1), [2]);
	assert.deepEqual(costs(FULL_MS - 1, 2), [1, 1]);
});

test('a mutant that costs nothing more never opens a process', () => {
	const batches = (price) => sizes(composeBatches(jobs(2), (job) => [job], price));
	assert.deepEqual(
		batches((job) => ({ trial: 0, run: job ? 0 : FULL_MS + 1 })),
		[2]
	);
	assert.deepEqual(
		batches((job) => ({ trial: job ? 0 : FULL_MS + 1, run: 0 })),
		[2]
	);
});
