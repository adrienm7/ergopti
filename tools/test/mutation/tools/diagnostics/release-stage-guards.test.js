// tools/test/mutation/tools/diagnostics/release-stage-guards.test.js

/**
 * ==============================================================================
 * MODULE: Release Stage Receiving Guard Tests
 * DESCRIPTION: Refusals of macos_release_stage_native_receiving.cjs that no
 * later check would catch, and the smallest values it still admits.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { load } = require('./lib/fake-guardian.cjs');

const RECEIPT = '/evidence/out/receipt.json';

/** A refused run publishes no success receipt and exits with status 1. */
async function refused(faults, why) {
	const world = await load(faults);
	assert.deepEqual(world.logs, [], why);
	assert.equal(world.errors.length, 1, why);
	assert.equal(world.process.exitCode, 1, why);
	assert.equal(world.files.has(RECEIPT), false, why);
}

/** An admitted run publishes its receipt. */
async function admitted(faults, why) {
	const world = await load(faults);
	assert.deepEqual(world.errors, [], why);
	assert.equal(world.files.has(RECEIPT), true, why);
}

test('a signal during the last guardian refuses the run', async () => {
	for (const signal of ['SIGTERM', 'SIGINT'])
		await refused({ during: (world, stage) => stage === 'INT' && world.signal(signal) }, signal);
});

test('a wrong exit status is refused even when the closed receipt agrees', async () => {
	for (const name of ['corpus', 'TERM', 'INT'])
		await refused(
			{
				native: { [name]: { status: 1 } },
				closed: { [name]: (closed) => (closed.exit_status = 1) }
			},
			name
		);
});

test('a repeated corpus row is refused although fifty names remain distinct', async () => {
	await refused({ corpus: (result) => result.observations.push({ ...result.observations[0] }) });
});

test('a corpus case name must be text, one character at least', async () => {
	await refused({ corpus: (result) => (result.observations[7].name = ['listed']) });
	await admitted({ corpus: (result) => (result.observations[7].name = 'x') });
});

test('the smallest process identifier is admitted for worker and helper', async () => {
	await admitted({ closed: { corpus: (c) => (c.worker_pid = c.group_id = 1) } }, 'worker');
	await admitted(
		{ packets: { TERM: (p) => (p.ready.helper_pid = p.sent.helper_pid = 1) } },
		'helper'
	);
});

test('less than one second of budget still starts the stimulus', async () => {
	await admitted({ clock: { 1: 119500000000n } });
});
