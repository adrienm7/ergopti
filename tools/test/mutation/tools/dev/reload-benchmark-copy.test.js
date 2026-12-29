// tools/test/mutation/tools/dev/reload-benchmark-copy.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Private Copy Tests
 * DESCRIPTION:
 * What bench-ahk-reload.cjs does to its private copy of the driver: the reload
 * the sources ask for by themselves is removed, a build folder left there is
 * reused, and an unfinished run says how far the reloads went.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { harness, run } from '../bench-ahk/lib/reload-machine.js';

const LIFECYCLE = 'core/lifecycle/engine/lifecycle.ahk';

test('the driver of the copy no longer reloads by itself for its AI graph', async (t) => {
	const machine = harness(t);
	let lifecycle = null;
	await run(machine, {}, (windows) => {
		lifecycle = fs.readFileSync(path.join(windows, LIFECYCLE), 'utf8');
	});
	// One such reload more than asked made the count of gaps meaningless.
	assert.ok(!lifecycle.includes('AiOffVariant_ScheduleRefresh'), lifecycle);
});

test('a compiled run reuses a build folder the copied sources already hold', async (t) => {
	const machine = harness(t);
	const result = await run(machine, { compiled: true }, (windows) => {
		fs.mkdirSync(path.join(windows, 'build'));
		fs.writeFileSync(path.join(windows, 'build', 'left-over'), 'old');
	});
	assert.equal(result.gaps.length, 5);
	assert.equal(machine.seen.compiles.length, 1);
});

test('an unfinished run says how many reloads the ledger counted', async (t) => {
	const machine = harness(t, { end: false });
	const ledger = (windows) => path.join(windows, '..', '..', 'ledger');
	await assert.rejects(
		run(machine, {}, (windows) => fs.writeFileSync(ledger(windows), 'xxx')),
		/deadline: 3 of 5 asked for;/
	);
});
