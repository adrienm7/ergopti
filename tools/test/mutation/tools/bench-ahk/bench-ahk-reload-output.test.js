// tools/test/mutation/tools/bench-ahk/bench-ahk-reload-output.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Output Behaviour Tests
 * DESCRIPTION:
 * What the reload benchmark prints of the driver's log: the bundle lines of a
 * healthy run, and the last lines and the first process of an unfinished one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { stamp, healthyLog, harness, run } from './lib/reload-machine.js';

test('the bundle lines of the log are printed, each cut at two hundred characters', async (t) => {
	const bundle = `${stamp(59, 0)} [INFO] [Bundle] ${'b'.repeat(300)}`;
	const machine = harness(t, {
		reloads: 2,
		args: ['--reloads=2'],
		log: healthyLog(2, [bundle])
	});
	await machine.load().main();
	assert.deepEqual(
		machine.logs.filter((line) => line.includes('[Bundle]')),
		[`  ${bundle.slice(0, 200)}`]
	);
});

test('the last lines end where the log does, and the first process is timed', async (t) => {
	const machine = harness(t, {
		end: false,
		log: '\n[ERROR] e\n\n',
		report: '',
		driverExit: 7
	});
	await assert.rejects(run(machine), (error) => {
		assert.ok(error.message.endsWith('The last lines of the log:\n\n[ERROR] e'), error.message);
		const [, lived] = /ended with 7 after (\d+) ms\./.exec(error.message);
		assert.ok(Number(lived) < 600000, lived);
		return true;
	});
});
