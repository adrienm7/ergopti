// tools/test/mutation/tools/test_runners/window_switch_receipts.test.js

/**
 * ==============================================================================
 * MODULE: What A Window Receipt Proves
 * DESCRIPTION:
 * Which fixtures the Linux window runner supervises and how, and what a supervisor
 * must say before its end is believed. The supervisor is played.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { LOST, READY, SCRIPT, good, receipts, settled, turn } from './lib/window_supervisor.js';

const DRIVER = repoPaths.abs('ergoptia.linux');

test('both fixtures run under their supervisor, one after the other', async () => {
	const { status, started, log, error, signals } = await receipts(good, {
		env: { ERGOPTI_NATIVE_LUA_CPATH: '/luv/?.so', LUA_CPATH: 'other' }
	});
	assert.deepEqual(
		[status, error, log],
		[0, [], ['[OK] Actual virtual X11 routing, input focus and owned settlement passed.']]
	);
	const fixture = (timeout, token, ...args) => [
		'tests/hardware/core/native_fixture_family.py',
		'--timeout',
		timeout,
		'--receipt-fd',
		'3',
		'--token',
		token,
		'--',
		'python3',
		...args
	];
	assert.deepEqual(
		started.map(({ command, args }) => [command, args]),
		[
			[
				'python3',
				fixture('30', started[0].token, 'tests/hardware/core/run_native_fixture_family_receipts.py')
			],
			[
				'python3',
				fixture(
					'160',
					started[1].token,
					'tests/hardware/core/run_window_switch_receipts.py',
					'--require-routing'
				)
			]
		]
	);
	for (const { args, options, token } of started) {
		assert.match(token, /^[0-9a-f]{32}$/);
		for (const script of [args[0], args[9]])
			assert.ok(fs.existsSync(path.join(DRIVER, script)), script);
		assert.deepEqual(options, {
			cwd: DRIVER,
			stdio: ['ignore', 'inherit', 'inherit', 'pipe'],
			env: {
				KEPT: '1',
				ERGOPTI_NATIVE_LUA_CPATH: '/luv/?.so',
				LUA_CPATH: '/luv/?.so',
				LUA_PATH: './?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;;'
			}
		});
	}
	assert.notEqual(started[0].token, started[1].token);
	assert.deepEqual(signals.eventNames(), [], 'the signals are let go');
	const plain = await receipts(good, { env: { LUA_CPATH: 'own' } });
	assert.equal(plain.started[0].options.env.LUA_CPATH, 'own');
});

test('another system says that nothing ran', async () => {
	const { status, started, log } = await receipts(good, { platform: 'darwin' });
	assert.deepEqual([status, started], [0, []]);
	assert.match(log[0], /^\[DEFERRED\] Native cursor-display window receipts require Linux/);
});

test('a fixture that fails ends the run with its status', async () => {
	const { status, started, log } = await receipts(({ say, end }) => {
		say(READY);
		say(settled({ status: 9 }));
		end(9);
	});
	assert.deepEqual([status, started.length, log], [9, 1, []]);
});

test('a receipt may come in pieces, or two at once', async () => {
	const { status } = await receipts(({ say, end, token, child }) => {
		const line = (frame) =>
			`${JSON.stringify({ version: 1, token, supervisor: child.pid, ...frame })}\n`;
		const both = line(READY) + line(settled());
		say(both.slice(0, 10));
		say(both.slice(10));
		end(0);
	});
	assert.equal(status, 0);
});

test('a supervisor that lacks what it needs is refused before anything ran', async () => {
	const refusal = {
		stage: 'refused',
		status: 1,
		acquired: 0,
		reaped: 0,
		closed: 0,
		namespace_absent: true
	};
	const refused = await receipts(({ say, end }) => {
		say(refusal);
		end(1);
	});
	assert.deepEqual([refused.status, refused.started.length, refused.unresolved], [1, 1, []]);
	assert.deepEqual(refused.error, [
		'[BLOCKED] Native supervisor prerequisite refused before child or namespace allocation.'
	]);
	for (const change of [
		{ status: 2 },
		{ acquired: 1 },
		{ reaped: 1 },
		{ closed: 1 },
		{ namespace_absent: false }
	]) {
		const { error } = await receipts(({ say, end }) => {
			say({ ...refusal, ...change });
			end(1);
		});
		assert.deepEqual(error, [LOST], JSON.stringify(change));
	}
	for (const before of [[READY], [refusal]]) {
		const { error } = await receipts(({ say, end }) => {
			for (const frame of [...before, refusal]) say(frame);
			end(1);
		});
		assert.deepEqual(error, [LOST]);
	}
});

const WRONG = {
	'nothing is said': ({ end }) => end(0),
	'it was never ready': ({ say, end }) => (say(settled()), end(0)),
	'it is ready twice': ({ say, end }) => (say(READY), say(READY), say(settled()), end(0)),
	'it settles twice': ({ say, end }) => (say(READY), say(settled()), say(settled()), end(0)),
	'it is ready again once settled': ({ say, end }) => (
		say(READY),
		say(settled()),
		say(READY),
		end(0)
	),
	'it never settled': ({ say, end }) => (say(READY), end(0)),
	'its status is another': ({ say, end }) => (say(READY), say(settled()), end(4)),
	'it was killed': ({ say, end }) => (say(READY), say(settled()), end(0, 'SIGKILL')),
	'its receipt never ended': ({ say, child }) => (
		say(READY),
		say(settled()),
		child.emit('close', 0, null)
	),
	'half a line is left': ({ say, end }) => (say(READY), say(settled()), say('{'), end(0)),
	'a line is not JSON': ({ say, end }) => (say('x\n'), say(READY), say(settled()), end(0)),
	'the stage is unknown': ({ say, end }) => (
		say(READY),
		say({ stage: 'other' }),
		say(settled()),
		end(0)
	),
	'the version is another': ({ say, end }) => (
		say({ ...READY, version: 2 }),
		say(settled()),
		end(0)
	),
	'the token is another': ({ say, end }) => (say({ ...READY, token: 'x' }), say(settled()), end(0)),
	'the supervisor is another': ({ say, end }) => (
		say({ ...READY, supervisor: 1 }),
		say(settled()),
		end(0)
	),
	'the receipt breaks': ({ say, end, receipt }) => (
		say(READY),
		receipt.emit('error', new Error('x')),
		say(settled()),
		end(0)
	),
	'a process was not reaped': ({ say, end }) => (say(READY), say(settled({ reaped: 2 })), end(0)),
	'a process was not closed': ({ say, end }) => (say(READY), say(settled({ closed: 2 })), end(0)),
	'the namespace is left': ({ say, end }) => (
		say(READY),
		say(settled({ namespace_absent: 1 })),
		end(0)
	),
	'a count is no whole number': ({ say, end }) => (
		say(READY),
		say(settled({ acquired: 1.5, reaped: 1.5, closed: 1.5 })),
		end(0)
	),
	'a count is negative': ({ say, end }) => (
		say(READY),
		say(settled({ acquired: -1, reaped: -1, closed: -1 })),
		end(0)
	),
	'it says too much': ({ say, end }) => (
		say(`${' '.repeat(4090)}\n`),
		say(READY),
		say(settled()),
		end(0)
	)
};
for (const [what, plays] of Object.entries(WRONG))
	test(`the end of a supervisor is not believed when ${what}`, async () => {
		const { status, started, error, log, unresolved } = await receipts(plays);
		assert.deepEqual([status, started.length, error.at(-1), log], [1, 1, LOST, []]);
		assert.deepEqual(unresolved, [
			{
				supervisor: 40,
				positiveAdmission: unresolved[0].positiveAdmission,
				reason: 'native-supervisor-authority-lost'
			}
		]);
	});

/** A whole receipt of this many bytes. */
const wholeOf = ({ say, end, token, child }, size) => {
	const frames = [READY, settled()].map((frame) => ({
		...{ version: 1, token, supervisor: child.pid },
		...frame
	}));
	const [ready, last] = frames.map((frame) => `${JSON.stringify(frame)}\n`);
	say(ready);
	say(last.replace('\n', `${' '.repeat(size - ready.length - last.length)}\n`));
	end(0);
};

test('a receipt of 4096 bytes is read, one more byte ends its supervisor', async () => {
	assert.equal((await receipts((given) => wholeOf(given, 4096))).status, 0);
	const { status, started } = await receipts((given) => wholeOf(given, 4097));
	assert.deepEqual([status, started[0].child.kills], [1, ['SIGTERM']]);
	const chatty = await receipts(
		(given) => {
			const { end } = given;
			wholeOf({ ...given, end: () => {} }, 4096);
			given.say(' ');
			end(0);
		},
		{ fixtures: [{ args: [], timeout: 1 }] }
	);
	assert.equal(chatty.status, 1, 'one that talks on after its end is not believed');
});

test('a supervisor whose receipt is broken is asked to end', async () => {
	for (const breaks of [
		({ say }) => say('not JSON\n'),
		({ receipt }) => receipt.emit('error', new Error('x'))
	]) {
		const { started } = await receipts((given) => {
			given.say(READY);
			breaks(given);
			given.end(0);
		});
		assert.deepEqual(started[0].child.kills, ['SIGTERM']);
	}
});

test('a supervisor that ended without settling is not signaled either', async () => {
	let supervisor;
	await receipts((given) => (supervisor = given), {
		async live({ signals }) {
			await turn();
			supervisor.say(READY);
			supervisor.end(0);
			signals.emit('SIGINT');
			assert.deepEqual(supervisor.child.kills, []);
		}
	});
});

test('the command ends with the status of the run', async () => {
	const process_ = fakeProcess({ platform: 'win32' });
	load(SCRIPT, { main: true, process: process_, fakes: { child_process: {} } });
	await turn();
	assert.equal(process_.exitCode, 0);
	const read = fakeProcess({ platform: 'win32' });
	load(SCRIPT, { process: read, fakes: { child_process: {} } });
	await turn();
	assert.equal(read.exitCode, undefined);
	const broken = fakeProcess({ platform: 'linux' });
	Object.defineProperty(broken, 'env', {
		get() {
			throw new Error('x');
		}
	});
	load(SCRIPT, { main: true, process: broken, fakes: { child_process: {} } });
	await turn();
	assert.equal(broken.exitCode, 1);
});
