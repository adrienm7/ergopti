// tools/test/outside_lots/releases/runs/managed_http_owner.test.cjs

/**
 * ==============================================================================
 * MODULE: Owner Of One Native Program Test
 * DESCRIPTION:
 * Each program of the native runs has one owner: it gives it its time and its sinks,
 * asks it once to stop, and says it is over only when its own receipt does. A double
 * plays the program, at a time the case sets.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { linux } = require('../../support/native_run_world.cjs');
const { PID, RUNNER, told } = require('../../support/managed_http_world.cjs');

/** Keeps the watchers that are set, and how often each looks, until `back`; `stop` ends them. */
function watchers() {
	const { setInterval } = global;
	const kept = [];
	const looks = [];
	global.setInterval = (...words) => {
		kept.push(setInterval(...words));
		looks.push(words[1]);
		return kept.at(-1);
	};
	return {
		looks,
		back: () => (global.setInterval = setInterval),
		stop: () => kept.forEach(clearInterval)
	};
}

/** Owns one program that a double plays, at a time the case sets. */
async function own(given = {}) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-owned-phase-'));
	const world = { work, time: 0n, killed: [], closed: [] };
	const child = Object.assign(new EventEmitter(), {
		pid: PID,
		exitCode: null,
		signalCode: null,
		kill(signal) {
			world.killed.push(signal);
			return given.kill ? given.kill() : true;
		}
	});
	world.child = child;
	world.receipt = path.join(work, 'one.owner');
	/** The program ends: its owner says so, then it closes. */
	world.end = (status = 0, change = {}) => {
		const kept = {
			schema: 1,
			phase: 'command',
			pid: PID,
			state: 'closed',
			cancelled: false,
			status
		};
		fs.writeFileSync(
			path.join(world.receipt, 'closed.json'),
			JSON.stringify({ ...kept, ...change }),
			{
				mode: 0o600
			}
		);
		child.exitCode = status;
		child.emit('close', status, null);
	};
	// What stays held stays for good: each case has a runner of its own.
	delete require.cache[RUNNER];
	const { ownPhase, requestActiveCancellation, hasRetainedPhases } = require(RUNNER);
	const watching = watchers();
	// Kept before the program starts: a case may replace it as it does.
	const { closeSync } = fs;
	Object.assign(world, {
		looks: watching.looks,
		requestActiveCancellation,
		hasRetainedPhases
	});
	const answer = ownPhase({
		command: 'program',
		args: ['word'],
		env: {},
		cwd: work,
		work,
		label: 'one',
		worker: 'worker',
		owner: 'owner',
		ownerSha: 'sha',
		kind: 'command',
		budgetMs: 1000,
		gateDeadline: 10n ** 15n,
		clock: () => world.time,
		graceMs: 60000,
		spawnChild: (command, vector, options) => {
			world.sinks = options.stdio.slice(1);
			world.vector = vector;
			if (given.refuses) throw new Error('no');
			return child;
		},
		...given.phase
	});
	watching.back();
	try {
		await given.act?.(world, answer);
		return { ...(await answer), world };
	} finally {
		fs.closeSync = closeSync;
		watching.stop();
		assert.equal(hasRetainedPhases(), given.held === true, 'what is held is told');
		fs.rmSync(work, { recursive: true, force: true });
	}
}

const ended = (more) => ({ status: 0, signal: null, error: null, stdout: '', stderr: '', ...more });

/** Lets the watcher of the owner look again. */
const watched = () => new Promise((resolve) => setTimeout(resolve, 60));

linux('a program has the time of its budget, and of what is left of the run', async () => {
	const seconds = async (budgetMs, gateDeadline, time = 0n) => {
		const { world } = await own({
			phase: { budgetMs, gateDeadline, clock: () => time },
			act({ child, end }) {
				child.emit('spawn');
				end();
			}
		});
		return world.vector[world.vector.indexOf('--budget') + 1];
	};
	const far = 10n ** 15n;
	assert.equal(await seconds(1000, far), '1');
	assert.equal(await seconds(1000, 500000000n), '0.5');
	assert.equal(await seconds(3600000, far), '1800');
	const none = await own({ phase: { budgetMs: 0 } });
	assert.deepEqual(told(none), ended({ status: null, error: 'acquisition_refused' }));
	assert.equal(none.world.vector, undefined, 'nothing is started without time');
	const late = await own({
		act(world) {
			world.child.emit('spawn');
			world.time = 1000000000n;
			world.end();
		}
	});
	assert.deepEqual(told(late), ended({ error: 'deadline' }));
});

linux('a program out of time, or that says too much, is asked once to stop', async () => {
	const late = await own({
		async act(world) {
			world.child.emit('spawn');
			world.time = 999999999n;
			await watched();
			assert.deepEqual(world.killed, []);
			world.time = 1000000000n;
			await watched();
			world.time = 0n;
			world.end(1, { cancelled: true });
		}
	});
	assert.deepEqual(
		[told(late), late.world.killed],
		[ended({ status: 1, error: 'deadline' }), ['SIGTERM']]
	);
	const bound = 1024 * 1024;
	const long = await own({
		async act(world) {
			world.child.emit('spawn');
			fs.writeSync(world.sinks[0], 'x'.repeat(bound));
			await watched();
			assert.deepEqual(world.killed, [], 'the last size that is read');
			fs.writeSync(world.sinks[0], 'x');
			await watched();
			world.end(1);
		}
	});
	assert.equal(long.error, 'capture_bound');
	assert.deepEqual([long.stdout, long.world.killed], ['', ['SIGTERM']]);
	const full = await own({
		act(world) {
			world.child.emit('spawn');
			fs.writeSync(world.sinks[1], 'y'.repeat(bound));
			world.end();
		}
	});
	assert.deepEqual([full.error, full.stderr.length], [null, bound]);
	const { fstatSync } = fs;
	const blind = await own({
		async act(world) {
			world.child.emit('spawn');
			fs.fstatSync = () => {
				throw new Error('blind');
			};
			await watched();
			fs.fstatSync = fstatSync;
			world.end(1);
		}
	});
	assert.equal(blind.error, 'capture_observation_refused');
});

linux('a stop waits for a program that starts, and never asks one that ended', async () => {
	const early = await own({
		act(world) {
			world.requestActiveCancellation();
			assert.deepEqual(world.killed, [], 'it has no number yet');
			world.child.emit('spawn');
			assert.deepEqual(world.killed, ['SIGTERM'], 'asked as soon as it has one');
			world.requestActiveCancellation();
			world.end(1);
		}
	});
	assert.deepEqual([early.error, early.world.killed], ['caller_cancelled', ['SIGTERM']]);
	for (const [field, value] of [
		['exitCode', 0],
		['signalCode', 'SIGKILL']
	]) {
		const over = await own({
			act(world) {
				world.child.emit('spawn');
				world.child[field] = value;
				world.requestActiveCancellation();
				world.end();
			}
		});
		assert.deepEqual([over.error, over.world.killed], ['caller_cancelled', []]);
	}
	for (const kill of [
		() => false,
		() => {
			throw new Error('gone');
		}
	]) {
		// The first reason is the one that is told.
		const refused = await own({
			kill,
			act(world) {
				world.child.emit('spawn');
				world.requestActiveCancellation();
				world.end(1);
			}
		});
		assert.deepEqual([refused.error, refused.world.killed.length], ['caller_cancelled', 1]);
	}
});

linux('a program that does not start, or is not said closed, is a failure', async () => {
	const absent = await own({
		act({ child }) {
			child.pid = undefined;
			child.emit('error', new Error('ENOENT'));
			child.emit('close', -2, null);
		}
	});
	assert.deepEqual(told(absent), ended({ status: -2, error: 'spawn_refused' }));
	const refused = await own({ refuses: true });
	assert.deepEqual(told(refused), ended({ status: null, error: 'acquisition_refused' }));
	const silent = await own({
		act({ child }) {
			child.emit('spawn');
			child.emit('close', 0, null);
		}
	});
	assert.deepEqual(told(silent), ended({ error: 'closure_receipt_refused' }));
	const other = await own({
		act({ child, end }) {
			child.emit('spawn');
			end(0, { pid: PID + 1 });
		}
	});
	assert.deepEqual(told(other), ended({ error: 'native_closure_unknown' }));
	const twice = await own({
		act({ child, end }) {
			child.emit('spawn');
			end();
			child.emit('close', 1, 'SIGKILL');
		}
	});
	assert.deepEqual(told(twice), ended());
});

test('a receipt is the whole one of this program', () => {
	const { phaseReceipt } = require(RUNNER);
	const good = {
		schema: 1,
		phase: 'command',
		pid: 1,
		state: 'closed',
		cancelled: false,
		status: 0
	};
	const read = (change, pid = 1, status = 0) =>
		Boolean(phaseReceipt({ ...good, ...change }, pid, 'command', status));
	assert.equal(read(), true);
	assert.equal(read({ status: 1 }, 1, 1), true);
	assert.equal(read({ status: 1, cancelled: true }, 1, 1), true);
	for (const [change, pid, status] of [
		[{ pid: 0 }, 0],
		[{ pid: -1 }, -1],
		[{ pid: 1.5 }, 1.5],
		[{ status: 2 }, 1, 2],
		[{ status: '0' }, 1, '0'],
		[{ status: 1 }],
		[{ cancelled: true }]
	])
		assert.equal(read(change, pid, status), false, JSON.stringify(change));
	for (const odd of [null, undefined, 'x']) assert.ok(!phaseReceipt(odd, 1, 'command', 0));
});

linux('a program that does not stop is held, and answers nothing', async () => {
	const held = ended({ status: null, error: 'owned_cleanup_pending' });
	const slow = await own({
		phase: { graceMs: 20 },
		async act(world, answer) {
			world.child.emit('spawn');
			world.requestActiveCancellation();
			assert.deepEqual(await answer, held);
			assert.equal(world.hasRetainedPhases(), true);
			// It ends at last: it is let go, and what was answered stays.
			world.end();
			assert.deepEqual(await answer, held);
		}
	});
	assert.deepEqual(told(slow), held);
	// One that started and cannot be listened to is not known to have ended.
	const deaf = await own({
		held: true,
		phase: {
			graceMs: 20,
			spawnChild: () => ({
				once() {
					throw new Error('deaf');
				}
			})
		}
	});
	assert.deepEqual(told(deaf), held);
});

linux('a sink that cannot be closed is a failure, and stays held', async () => {
	const unclosable = (world) => {
		const { closeSync } = fs;
		fs.closeSync = (descriptor) => {
			closeSync(descriptor);
			if (descriptor === world.last) throw new Error('EIO');
		};
	};
	const ran = await own({
		held: true,
		act(world) {
			[, world.last] = world.sinks;
			unclosable(world);
			world.child.emit('spawn');
			world.end();
		}
	});
	assert.deepEqual(told(ran), ended({ error: 'sink_closure_unknown' }));
	const world = {};
	const never = await own({
		held: true,
		phase: {
			spawnChild(_command, _vector, { stdio }) {
				[, , world.last] = stdio;
				unclosable(world);
				throw new Error('no');
			}
		}
	});
	assert.deepEqual(told(never), ended({ status: null, error: 'acquisition_refused' }));
});

linux('an output is looked at forty times a second, and never by a number given back', async () => {
	const { fstatSync } = fs;
	const looked = [];
	const world = {};
	const never = await own({
		held: true,
		phase: {
			spawnChild(_command, _vector, { stdio }) {
				[, world.first, world.last] = stdio;
				const { closeSync } = fs;
				fs.closeSync = (descriptor) => {
					closeSync(descriptor);
					if (descriptor === world.last) throw new Error('EIO');
				};
				throw new Error('no');
			}
		},
		async act({ looks }) {
			assert.deepEqual(looks, [25]);
			fs.fstatSync = (descriptor, ...rest) => {
				looked.push(descriptor);
				return fstatSync(descriptor, ...rest);
			};
			try {
				await watched();
			} finally {
				fs.fstatSync = fstatSync;
			}
		}
	});
	assert.equal(never.error, 'acquisition_refused');
	// Both numbers were given back: another file may have them now.
	for (const descriptor of [world.first, world.last]) assert.ok(!looked.includes(descriptor));
});

linux('a program has fifteen seconds to stop, unless told otherwise', async () => {
	const { setTimeout: real } = global;
	const waits = [];
	const { error } = await own({
		phase: { graceMs: undefined },
		act(world) {
			world.child.emit('spawn');
			global.setTimeout = (act, time, ...rest) => {
				waits.push(time);
				return real(act, time, ...rest);
			};
			try {
				world.requestActiveCancellation();
			} finally {
				global.setTimeout = real;
			}
			world.end(1);
		}
	});
	assert.deepEqual([error, waits], ['caller_cancelled', [15000]]);
});

linux('a program whose time is no whole number is never started, and can be stopped', async () => {
	delete require.cache[RUNNER];
	const { ownPhase, requestActiveCancellation } = require(RUNNER);
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-odd-budget-'));
	try {
		const phase = { work, label: 'one', budgetMs: 0.5, gateDeadline: 1n, spawnChild: assert.fail };
		await assert.rejects(ownPhase(phase), RangeError);
		assert.doesNotThrow(requestActiveCancellation);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
});
