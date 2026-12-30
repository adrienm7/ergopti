// tests/job_slots.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Job Slots
 * DESCRIPTION:
 * Every unit of a run is run, whatever the slots and the server do: a unit without a
 * result, or a server that vanished, must fail the run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { temporaryPrefix, variable } = require('../src/identity.cjs');

// Before the module is loaded: it keeps the function it starts its server with.
const { spawn, spawnSync } = childProcess;
let started = null;
childProcess.spawn = (...args) => {
	const child = spawn(...args);
	started = { child, options: args[2], unref: child.stdin.unref.bind(child.stdin), unrefs: 0 };
	child.stdin.unref = () => {
		started.unrefs += 1;
		return started.unref();
	};
	return child;
};
const Slots = require('../src/job_slots.cjs');

const LIBRARY = require.resolve('../src/job_slots.cjs');
const turn = () => new Promise((resolve) => setTimeout(resolve, 30));

/** An address nothing listens on yet. */
function address(t) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix('address')));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	return process.platform === 'win32'
		? `\\\\.\\pipe\\${path.basename(folder)}`
		: path.join(folder, 'slots.sock');
}

/** A server in this process, and the environment that names it. */
async function served(t, slots) {
	const at = address(t);
	const server = Slots.serveSlots(at, slots);
	t.after(() => server.close());
	await once(server, 'listening');
	return { [Slots.ADDRESS_VARIABLE]: at };
}

test('a host runs one unit for each core, at least one', (t) => {
	assert.equal(Slots.ADDRESS_VARIABLE, variable('JOB_SLOTS'));
	t.mock.method(os, 'availableParallelism', () => 6);
	assert.equal(Slots.hostJobs(), 6);
	os.availableParallelism.mock.mockImplementation(() => 0);
	assert.equal(Slots.hostJobs(), 1);
});

test('a server without a slot is refused', () => {
	for (const slots of [0, -1, 1.5, Number.NaN, '2'])
		assert.throws(() => Slots.serveSlots('unused', slots), {
			message: 'A positive slot count is required.'
		});
});

test('slots go to the longest unit waiting, one at a time each', async (t) => {
	const environment = await served(t, 2);
	const held = [await Slots.acquireSlot(1, environment), await Slots.acquireSlot(1, environment)];
	const order = [];
	const releases = [];
	const waiting = ['x', 3, 0.5, 9, 5].map((seconds) =>
		Slots.acquireSlot(seconds, environment).then((release) => {
			order.push(seconds);
			releases.push(release);
		})
	);
	await turn();
	assert.deepEqual(order, [], 'both slots are held');
	held[0]();
	await turn();
	assert.deepEqual(order, [9]);
	held[1]();
	await turn();
	assert.deepEqual(order, [9, 5]);
	releases[0]();
	await turn();
	assert.deepEqual(order, [9, 5, 3]);
	for (let index = 1; index < 3; index += 1) {
		releases[index]();
		await turn();
	}
	await Promise.all(waiting);
	assert.deepEqual(order.slice(0, 4), [9, 5, 3, 0.5]);
	assert.equal(order[4], 'x', 'a wait nobody can read is the shortest');
	for (const release of releases) release();
});

test('units as long as each other start in the order they asked', async (t) => {
	const environment = await served(t, 1);
	const release = await Slots.acquireSlot(1, environment);
	const order = [];
	const waiting = [];
	for (const name of ['first', 'second', 'third']) {
		waiting.push(
			Slots.acquireSlot(5, environment).then((free) => {
				order.push(name);
				free();
			})
		);
		await turn();
	}
	release();
	await Promise.all(waiting);
	assert.deepEqual(order, ['first', 'second', 'third']);
});

test('a unit that gives up waiting takes no slot', async (t) => {
	const environment = await served(t, 1);
	const first = await Slots.acquireSlot(1, environment);
	const impatient = net.connect(environment[Slots.ADDRESS_VARIABLE]);
	await once(impatient, 'connect');
	impatient.write('99\n');
	await turn();
	const patient = Slots.acquireSlot(1, environment);
	await turn();
	impatient.destroy();
	await turn();
	first();
	const release = await patient;
	let isGranted = false;
	const last = Slots.acquireSlot(1, environment).then((free) => {
		isGranted = true;
		free();
	});
	await turn();
	assert.equal(isGranted, false, 'it gave back no slot it had');
	release();
	await last;
});

test('a request in pieces, or asked twice, is one request', async (t) => {
	const environment = await served(t, 2);
	const socket = net.connect(environment[Slots.ADDRESS_VARIABLE]);
	await once(socket, 'connect');
	const heard = [];
	socket.on('data', (chunk) => heard.push(String(chunk)));
	socket.write('1');
	await turn();
	assert.deepEqual(heard, []);
	socket.write('2\n');
	await turn();
	socket.write('5\n');
	await turn();
	assert.deepEqual(heard, ['go\n'], 'one slot of the two');
	(await Slots.acquireSlot(1, environment))();
	socket.destroy();
});

test('a connection that breaks does not break the server', async (t) => {
	const at = address(t);
	const server = Slots.serveSlots(at, 1);
	t.after(() => server.close());
	await once(server, 'listening');
	server.once('connection', (socket) => socket.emit('error', new Error('reset')));
	(await Slots.acquireSlot(1, { [Slots.ADDRESS_VARIABLE]: at }))();
});

test('without a server a slot is granted at once', async () => {
	const release = await Slots.acquireSlot(1, {});
	assert.equal(release(), undefined);
});

test('a server that is not there, or goes, is an error', async (t) => {
	await assert.rejects(
		Slots.acquireSlot(1, { [Slots.ADDRESS_VARIABLE]: address(t) }),
		/^Error: The job slot server is unreachable: connect ENOENT/
	);
	const at = address(t);
	const deaf = net.createServer((socket) => socket.on('data', () => socket.destroy()));
	deaf.listen(at);
	t.after(() => deaf.close());
	await once(deaf, 'listening');
	await assert.rejects(Slots.acquireSlot(1, { [Slots.ADDRESS_VARIABLE]: at }), {
		message: 'The job slot server closed before granting a slot.'
	});
});

/** Units that note when they start and end. */
function units(...seconds) {
	const seen = { started: [], most: 0 };
	let running = 0;
	const list = seconds.map((each, index) => ({
		seconds: each,
		run: async () => {
			seen.started.push(index);
			running += 1;
			seen.most = Math.max(seen.most, running);
			await turn();
			running -= 1;
			return `result ${index}`;
		}
	}));
	return { list, seen };
}

test('a pool runs every unit, the longest first, and answers in their own order', async () => {
	const { list, seen } = units(1, 5, 5, 3);
	assert.deepEqual(await Slots.runPool(list, 2, {}), [
		'result 0',
		'result 1',
		'result 2',
		'result 3'
	]);
	assert.deepEqual(seen, { started: [1, 2, 3, 0], most: 2 });
	assert.deepEqual(await Slots.runPool([], 3, {}), []);
	for (const jobs of [0, 1.5, undefined])
		await assert.rejects(Slots.runPool(list, jobs, {}), {
			message: 'A positive job count is required.'
		});
});

test('a pool keeps within the slots of the run, and gives them back after a failure', async (t) => {
	const environment = await served(t, 1);
	const { list, seen } = units(1, 2, 3);
	await Slots.runPool(list, 3, environment);
	assert.equal(seen.most, 1);
	const failing = { seconds: 1, run: () => Promise.reject(new Error('red')) };
	await assert.rejects(Slots.runPool([failing], 1, environment), /red/);
	(await Slots.acquireSlot(1, environment))();
	process.env[Slots.ADDRESS_VARIABLE] = address(t);
	t.after(() => delete process.env[Slots.ADDRESS_VARIABLE]);
	await assert.rejects(Slots.runPool(list, 1), /unreachable/, 'the environment of the process');
	await assert.rejects(Slots.acquireSlot(1), /unreachable/);
});

test('the server of a run is a process that ends with it', async () => {
	const server = Slots.startSlotServer(1);
	const environment = { [Slots.ADDRESS_VARIABLE]: server.address };
	const release = await Slots.acquireSlot(1, environment);
	let isGranted = false;
	const next = Slots.acquireSlot(1, environment).then((free) => {
		isGranted = true;
		free();
	});
	await turn();
	assert.equal(isGranted, false);
	release();
	await next;
	if (process.platform !== 'win32') {
		assert.equal(path.basename(server.address), 'slots.sock');
		assert.ok(path.basename(path.dirname(server.address)).startsWith(temporaryPrefix('slots')));
	}
	assert.deepEqual([started.options.windowsHide, started.unrefs], [true, 1]);
	assert.equal(started.child.killed, false);
	server.stop();
	assert.equal(started.child.killed, true);
	assert.equal(fs.existsSync(path.dirname(server.address)), false);
	await turn();
	await assert.rejects(Slots.acquireSlot(1, environment));
});

/** Runs a script in a process of its own, with a bound far above its need. */
const script = (text) =>
	spawnSync(process.execPath, ['-e', text], { encoding: 'utf8', timeout: 30000 });

test(
	'a run that starts a server ends without stopping it, and the server too',
	{ skip: process.platform === 'win32' },
	async () => {
		const done = script(
			`const { address } = require(${JSON.stringify(LIBRARY)}).startSlotServer(); console.log(address);`
		);
		assert.equal(done.status, 0, done.stderr);
		await turn();
		await turn();
		await assert.rejects(
			Slots.acquireSlot(1, { [Slots.ADDRESS_VARIABLE]: done.stdout.trim() }),
			/unreachable/
		);
		fs.rmSync(path.dirname(done.stdout.trim()), { recursive: true, force: true });
	}
);

test('a server that cannot listen says so and fails', () => {
	const absent = path.join(os.tmpdir(), temporaryPrefix('absent'), 'deep', 'slots.sock');
	const done = spawnSync(process.execPath, [LIBRARY, absent, '1', `${absent}.ready`], {
		encoding: 'utf8',
		input: '',
		timeout: 30000
	});
	assert.equal(done.status, 1);
	assert.match(done.stderr, /^job slots: listen /);
});

test('a server that never gets ready stops the run after a minute', (t) => {
	const times = [1000, 60999, 61000, 61001];
	let looks = 0;
	t.mock.method(Date, 'now', () => times[looks++]);
	t.mock.method(fs, 'existsSync', () => false);
	const wait = t.mock.method(Atomics, 'wait', () => {});
	assert.throws(() => Slots.startSlotServer(1), { message: 'The job slot server did not start.' });
	assert.equal(looks, 4);
	assert.equal(started.child.killed, true);
	assert.deepEqual(
		wait.mock.calls.map((call) => call.arguments.slice(1)),
		[
			[0, 0, 10],
			[0, 0, 10]
		]
	);
});

test('on Windows the address of the server is a named pipe', async (t) => {
	const own = Object.getOwnPropertyDescriptor(process, 'platform');
	Object.defineProperty(process, 'platform', { ...own, value: 'win32' });
	t.after(() => Object.defineProperty(process, 'platform', own));
	const here = process.cwd();
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix('pipe')));
	process.chdir(folder);
	t.after(() => {
		process.chdir(here);
		fs.rmSync(folder, { recursive: true, force: true });
	});
	const server = Slots.startSlotServer(1);
	server.stop();
	assert.ok(server.address.startsWith(`\\\\.\\pipe\\${temporaryPrefix('slots')}`));
});

test('the server ends well with its parent, however that one ends', async (t) => {
	const at = address(t);
	const closed = spawnSync(process.execPath, [LIBRARY, at, '1', `${at}.ready`], {
		encoding: 'utf8',
		input: '',
		timeout: 30000
	});
	assert.deepEqual([closed.status, closed.stderr], [0, '']);
	const double = `${at}.cjs`;
	fs.writeFileSync(
		double,
		"setTimeout(() => process.stdin.emit('error', new Error('broken pipe')), 100);"
	);
	const broken = spawn(process.execPath, ['--require', double, LIBRARY, `${at}2`, '1', `${at}.r`], {
		stdio: ['pipe', 'ignore', 'ignore'],
		timeout: 30000
	});
	const [status] = await once(broken, 'exit');
	assert.equal(status, 0);
});

test('two pools on one server never run more units than its slots', async () => {
	const server = Slots.startSlotServer(2);
	const environment = { [Slots.ADDRESS_VARIABLE]: server.address };
	let running = 0;
	let peak = 0;
	const unit = (seconds) => ({
		seconds,
		run: async () => {
			peak = Math.max(peak, ++running);
			await new Promise((resolve) => setTimeout(resolve, 20));
			running--;
			return seconds;
		}
	});
	try {
		const pools = [
			[1, 2, 3],
			[4, 5, 6]
		].map((all) => Slots.runPool(all.map(unit), 3, environment));
		assert.deepEqual(
			await Promise.all(pools),
			[
				[1, 2, 3],
				[4, 5, 6]
			],
			'results keep the order given'
		);
		assert.equal(peak, 2);
	} finally {
		server.stop();
	}
});
