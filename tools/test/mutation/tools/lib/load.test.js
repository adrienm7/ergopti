// tools/test/mutation/tools/lib/load.test.js

/**
 * ==============================================================================
 * MODULE: Awaited Condition Tests
 * DESCRIPTION:
 * A wait of these tests follows the work of its own process, not the clock: on a
 * loaded machine one second passed before an in-process server had answered.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from './load.cjs';

const { until } = loader;

/** Holds the event loop as a busy machine does, past one second. */
const STALL_MS = 1100;

test('a process that did not run for a second has not failed the wait', async () => {
	let asked = 0;
	await until(() => {
		if (++asked === 2) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, STALL_MS);
		return asked === 5;
	});
	assert.equal(asked, 5);
});

test('a condition that never holds ends the wait after the turns given', async () => {
	let asked = 0;
	await assert.rejects(
		until(() => (asked++, false), 3),
		{ message: 'The awaited condition never held.' }
	);
	assert.equal(asked, 4);
});
