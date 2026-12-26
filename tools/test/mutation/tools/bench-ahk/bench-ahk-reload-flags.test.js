// tools/test/mutation/tools/bench-ahk/bench-ahk-reload-flags.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Flag Tests
 * DESCRIPTION:
 * What --trace, --slow-keys and --no-loss change in a run of
 * dev/bench-ahk-reload.cjs, on the fake machine.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import scripts from '../../../../dev/ahk/ahk-reload-scripts.cjs';
import { APP, harness } from './lib/reload-machine.js';

/** A trace module that records its calls and reports one loss. */
function fakeTracing(calls, lost) {
	return {
		readTrace: () => '',
		traceKeys: (windows) => calls.push(['traceKeys', windows]),
		traceFunctions: () => '; traced\n',
		slowKeys: (windows) => calls.push(['slowKeys', windows]),
		describeLosses: (typed, trace) => {
			calls.push(['describe', typed, trace]);
			return ['the loss'];
		},
		lostPresses: () => lost
	};
}

test('--trace marks the copy, appends the trace functions and tells each loss', async (t) => {
	const calls = [];
	const machine = harness(t, { args: ['--trace'], tracing: fakeTracing(calls, [10]) });
	await machine.load().main();
	assert.equal(machine.seen.files.driver, `${scripts.driverScript(APP, 5)}; traced\n`);
	assert.deepEqual(
		calls.map(([name]) => name),
		['traceKeys', 'describe']
	);
	assert.equal(calls[0][1], machine.seen.windows);
	assert.equal(calls[1][2], '', 'no driver wrote a trace');
	assert.ok(machine.logs.includes('A press came out nowhere:\nthe loss'));
});

test('--slow-keys slows the keys of the copy, and nothing is traced', async (t) => {
	const calls = [];
	const machine = harness(t, { args: ['--slow-keys'], tracing: fakeTracing(calls, []) });
	await machine.load().main();
	assert.deepEqual(calls, [['slowKeys', machine.seen.windows]]);
	assert.equal(machine.seen.files.driver, scripts.driverScript(APP, 5));
	assert.ok(machine.logs.includes('Presses lost: 0 in 5 reloads.'));
});

test('--no-loss fails a run that lost a press, and only that one', async (t) => {
	for (const [args, lost, code] of [
		[['--no-loss'], [10], 1],
		[['--no-loss'], [], undefined],
		[[], [10], undefined]
	]) {
		const machine = harness(t, { args, tracing: fakeTracing([], lost) });
		await machine.load().main();
		assert.equal(machine.proc.exitCode, code, `${args} ${lost.length}`);
	}
});
