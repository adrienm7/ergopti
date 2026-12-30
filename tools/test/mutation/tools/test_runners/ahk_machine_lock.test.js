// tools/test/mutation/tools/test_runners/ahk_machine_lock.test.js

/**
 * ==============================================================================
 * MODULE: The Lock Of The Windows Test Machine
 * DESCRIPTION:
 * Two runners never hold the machine together, whoever is refused learns who holds
 * it, and a holder that says nothing useful is still a holder.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { createRequire } from 'node:module';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const {
	DEFAULT_LOCK_NAME,
	acquireMachineLock,
	readHolder
} = require('../../../ahk-machine-lock.cjs');
const SCRIPT = tool('test', 'ahk-machine-lock.cjs');
const ALONE =
	'Two runners would share the clipboard, the focus and injected input. Wait for it to end, or pass --wait to queue behind it.';
let count = 0;
const fresh = () => `ergopti-lock-test-${process.pid}-${++count}`;
const closed = (server) => new Promise((resolve) => server.close(resolve));

/** Holds a lock with a server that answers what the test says. */
async function heldBy(t, name, answer) {
	const server = net.createServer(answer);
	await new Promise((resolve) => server.listen(path.join(os.tmpdir(), `${name}.sock`), resolve));
	t.after(() => closed(server));
}

test('a free lock is taken, and says who holds it until it is closed', async () => {
	const name = fresh();
	const holder = { pid: 1, checkout: 'D:/one', commit: 'abc', started: 'now' };
	const server = await acquireMachineLock(holder, { name });
	assert.deepEqual(await readHolder(name), holder);
	await assert.rejects(acquireMachineLock({}, { name }), {
		message: `Another AHK runner holds this machine: PID 1 in D:/one at abc, since now. ${ALONE}`
	});
	await closed(server);
	assert.equal(await readHolder(name), null);
	await closed(await acquireMachineLock({}, { name }));
});

test('a holder that does not say who it is keeps the lock', async (t) => {
	for (const answer of [
		(socket) => socket.end('not json'),
		(socket) => socket.end(),
		(socket) => socket.end('null'),
		(socket) => socket.destroy()
	]) {
		const name = fresh();
		await heldBy(t, name, answer);
		await assert.rejects(acquireMachineLock({}, { name }), {
			message: `Another AHK runner holds this machine: another runner (it did not say which). ${ALONE}`
		});
	}
});

test('a wait asks again until its time is over, and says once who it waits for', async (t) => {
	const name = fresh();
	const server = await acquireMachineLock(
		{ pid: 7, checkout: 'c', commit: 'd', started: 's', only: 'o' },
		{ name }
	);
	t.after(() => closed(server));
	const said = [];
	const started = Date.now();
	await assert.rejects(
		acquireMachineLock(
			{},
			{ name, waitMinutes: 0.005, pollMs: 40, log: (line) => said.push(line) }
		),
		/injected input\. Gave up after 0\.005 minute\(s\)\.$/
	);
	assert.ok(Date.now() - started >= 300);
	assert.deepEqual(said, [
		'Waiting for the machine lock, held by PID 7 in c at d, since s, --only="o".'
	]);
});

/** Loads the lock with a network the test plays. */
function played(create, { platform = 'linux', connect } = {}) {
	const addresses = [];
	const console_ = fakeConsole();
	const { exports } = load(SCRIPT, {
		process: fakeProcess({ platform }),
		console: console_,
		fakes: {
			net: {
				createServer(answer) {
					const server = new EventEmitter();
					server.listen = (address, ready) => {
						addresses.push(address);
						const error = create(addresses.length);
						if (error) server.emit('error', Object.assign(new Error(error), { code: error }));
						else ready();
					};
					server.answer = answer;
					return server;
				},
				connect(address) {
					const socket = new EventEmitter();
					socket.destroyed = 0;
					socket.destroy = () => (socket.destroyed += 1);
					socket.setTimeout = (ms, over) => {
						socket.timeout = { ms, over };
					};
					setImmediate(() => connect(socket, address));
					return socket;
				}
			}
		}
	});
	return { ...exports, addresses, console: console_ };
}

test('the lock is a pipe of the whole machine on Windows', async () => {
	const world = played(() => null, { platform: 'win32' });
	const server = await world.acquireMachineLock({ pid: 1 });
	assert.deepEqual(world.addresses, [`\\\\.\\pipe\\${DEFAULT_LOCK_NAME}`]);
	const socket = new EventEmitter();
	const ends = [];
	let destroyed = 0;
	Object.assign(socket, { end: (text) => ends.push(text), destroy: () => (destroyed += 1) });
	server.answer(socket);
	assert.deepEqual(ends, ['{"pid":1}']);
	socket.emit('error', new Error('left'));
	assert.equal(destroyed, 1, 'a runner that left while it was told is no error');
});

test('an error that is not a held lock is told as it is', async () => {
	await assert.rejects(played(() => 'EACCES').acquireMachineLock({}), { code: 'EACCES' });
});

test('a holder that does not answer is given two seconds', async () => {
	let seen;
	const world = played(() => 'EADDRINUSE', {
		connect(socket) {
			seen = socket;
			socket.emit('data', '{"pid":');
			socket.timeout.over();
		}
	});
	assert.equal(await world.readHolder('n'), null);
	assert.deepEqual([seen.timeout.ms, seen.destroyed], [2000, 1]);
});

/** Lets the promises and the played network of a turn settle. */
async function turn() {
	for (let count_ = 0; count_ < 5; count_++) await new Promise((resolve) => setImmediate(resolve));
}

test('a waiter gives up at the minute it was given, not one look later', async (t) => {
	t.mock.timers.enable({ apis: ['setTimeout', 'Date'] });
	const world = played(() => 'EADDRINUSE', {
		connect: (socket) => socket.emit('error', new Error('gone'))
	});
	let refused = null;
	world.acquireMachineLock({}, { waitMinutes: 1 }).catch((error) => (refused = error.message));
	for (let looked = 1; looked <= 12; looked++) {
		await turn();
		assert.deepEqual([world.addresses.length, refused], [looked, null]);
		t.mock.timers.tick(5000);
	}
	await turn();
	assert.equal(world.addresses.length, 13);
	assert.match(refused, /Gave up after 1 minute\(s\)\.$/);
});

test('a waiter takes the lock once it is free, looking every five seconds', async (t) => {
	t.mock.timers.enable({ apis: ['setTimeout'] });
	const world = played((attempt) => (attempt < 3 ? 'EADDRINUSE' : null), {
		connect: (socket) => socket.emit('error', new Error('gone'))
	});
	let taken = false;
	const waiting = world.acquireMachineLock({}, { waitMinutes: 1 }).then(() => (taken = true));
	await turn();
	t.mock.timers.tick(4999);
	await turn();
	assert.equal(world.addresses.length, 1);
	t.mock.timers.tick(1);
	await turn();
	assert.deepEqual([world.addresses.length, taken], [2, false]);
	t.mock.timers.tick(5000);
	await waiting;
	assert.deepEqual(world.console.out, [
		'Waiting for the machine lock, held by another runner (it did not say which).'
	]);
});
