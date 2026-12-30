// tools/test/mutation/tools/test_runners/window_switch_signals.test.js

/**
 * ==============================================================================
 * MODULE: How An Interruption Reaches A Window Supervisor
 * DESCRIPTION:
 * What the Linux window runner signals, how long it insists, and what it keeps of a
 * supervisor it lost. The supervisor and the clock are played.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import test from 'node:test';
import { LOST, READY, good, receipts, settled, turn } from './lib/window_supervisor.js';

test('a count of nothing is whole', async () => {
	const { status } = await receipts(
		({ say, end }) => (say(READY), say(settled({ acquired: 0, reaped: 0, closed: 0 })), end(0))
	);
	assert.equal(status, 0);
});

test('whether the lost supervisor was admitted is kept, and blocks the next run', async () => {
	const debts = new Map();
	const first = await receipts(({ say, end }) => (say(READY), end(0)), { debts });
	assert.equal(first.status, 1);
	assert.deepEqual(
		[...debts.values()],
		[{ supervisor: 40, positiveAdmission: true, reason: 'native-supervisor-authority-lost' }]
	);
	assert.deepEqual([...debts.keys()], [first.started[0].token]);
	const next = await receipts(good, { debts });
	assert.deepEqual([next.status, next.started], [1, []]);
	assert.deepEqual(next.error, [
		'[BLOCKED] Earlier native supervisor loss has unresolved descendant debt; external ownership proof is required.'
	]);
	const never = await receipts(({ end }) => end(0));
	assert.equal(never.unresolved[0].positiveAdmission, false);
});

test('a supervisor that cannot start is told', async () => {
	const thrown = await receipts(good, {
		spawn() {
			throw new Error('EACCES');
		}
	});
	assert.deepEqual(
		[thrown.status, thrown.error],
		[1, ['[FAIL] Native fixture launch refused: EACCES']]
	);
	const absent = await receipts(({ child, end }) => {
		child.emit('error', new Error('ENOENT python3'));
		end(null);
	});
	assert.deepEqual(
		[absent.status, absent.error],
		[1, ['[FAIL] Native fixture could not run: ENOENT python3', LOST]]
	);
	const mute = await receipts(good, {
		spawn() {
			const child = new EventEmitter();
			setImmediate(() => child.emit('close', 0, null));
			return child;
		}
	});
	assert.deepEqual([mute.status, mute.error], [1, [LOST]], 'without a receipt to read');
});

for (const [kind, code] of [
	['SIGINT', 130],
	['SIGTERM', 143]
])
	test(`${kind} reaches the supervisor once it is ready, and nothing starts after it`, async () => {
		let supervisor;
		const { status, started } = await receipts((given) => (supervisor = given), {
			async live({ signals }) {
				await turn();
				signals.emit(kind);
				signals.emit(kind === 'SIGINT' ? 'SIGTERM' : 'SIGINT');
				assert.deepEqual(supervisor.child.kills, [], 'one that is not ready owns nothing yet');
				supervisor.say(READY);
				assert.deepEqual(supervisor.child.kills, [kind], 'the first signal counts');
				signals.emit(kind);
				assert.deepEqual(supervisor.child.kills, [kind], 'it is sent once');
				supervisor.say(settled());
				supervisor.end(0);
			}
		});
		assert.deepEqual([status, started.length], [code, 1]);
	});

/** Timers the test moves by hand. */
function handTimers() {
	const set = new Map();
	let last = 0;
	const add = (kind) => (job, ms) => (set.set(++last, { kind, job, ms }), last);
	const clear = (id) => set.delete(id);
	return {
		set,
		of: (kind) => [...set.values()].filter((one) => one.kind === kind),
		globals: {
			setTimeout: add('once'),
			setInterval: add('again'),
			clearTimeout: clear,
			clearInterval: clear
		}
	};
}

test('a signal that is refused is sent again, until the supervisor takes it', async () => {
	const timers = handTimers();
	let supervisor;
	const { status } = await receipts((given) => (supervisor = given), {
		timers: timers.globals,
		async live({ signals }) {
			await turn();
			const answers = [false, new Error('ESRCH'), true];
			supervisor.child.kill = (kind) => {
				supervisor.child.kills.push(kind);
				const answer = answers.shift();
				if (answer instanceof Error) throw answer;
				return answer;
			};
			supervisor.say(READY);
			signals.emit('SIGTERM');
			const [{ job, ms }] = timers.of('again');
			assert.equal(ms, 25);
			for (let count = 1; count <= 4; count++) {
				assert.equal(supervisor.child.kills.length, Math.min(count, 3));
				job();
			}
			supervisor.say(settled({ status: 143 }));
			supervisor.end(143);
		}
	});
	assert.equal(status, 143);
	assert.equal(timers.set.size, 0, 'no timer outlives its fixture');
});

test('a fixture that lasts fifteen seconds too long is asked to end', async () => {
	const timers = handTimers();
	let supervisor;
	const { status } = await receipts((given) => (supervisor = given), {
		timers: timers.globals,
		fixtures: [{ args: ['x.py'], timeout: 7 }],
		async live() {
			await turn();
			supervisor.say(READY);
			const [{ job, ms }] = timers.of('once');
			assert.equal(ms, 22000);
			job();
			assert.deepEqual(supervisor.child.kills, ['SIGTERM']);
			supervisor.say(settled({ status: 143 }));
			timers.of('again')[0].job();
			assert.equal(supervisor.child.kills.length, 1);
			supervisor.end(143);
		}
	});
	assert.equal(status, 143);
});

test('a supervisor that settled, or ended, is no longer signaled', async () => {
	let supervisor;
	const { status } = await receipts((given) => (supervisor = given), {
		fixtures: [{ args: ['x.py'], timeout: 7 }],
		async live({ signals }) {
			await turn();
			supervisor.say(READY);
			supervisor.say(settled());
			signals.emit('SIGINT');
			supervisor.end(0);
			signals.emit('SIGINT');
			assert.deepEqual(supervisor.child.kills, []);
		}
	});
	assert.equal(status, 0, 'its last fixture had passed');
});
