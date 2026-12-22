// tools/test/lib/job-slots.cjs

/**
 * ==============================================================================
 * MODULE: Job Slots
 * DESCRIPTION:
 * Shares the host's cores between every test runner of one verify-change run.
 * The JS runner and the Lua shard runners each hold more work than the host has
 * cores; each unit of work asks one small server for a slot before it starts.
 *
 * FEATURES & RATIONALE:
 * 1. Fixed shares (three JS runners beside two whole Lua suites) oversubscribed
 *    a 4-core host while all ran and left cores idle as soon as one ended.
 * 2. The longest waiting unit starts first, whichever runner holds it, so a
 *    long check never starts last and ends the run alone.
 * 3. A slot is an open connection: a runner that dies gives its slots back
 *    without any cleanup, and the server ends with the process that started it.
 * 4. The server is a child process, because verify-change waits synchronously
 *    for its foreground gates and could not answer meanwhile.
 * 5. Without a server (a runner started by hand, CI) a runner bounds itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');

const ADDRESS_VARIABLE = 'ERGOPTI_JOB_SLOTS';
const GRANT = 'go\n';
// A server that cannot listen must fail the run instead of holding it.
const START_TIMEOUT_MS = 30000;

/**
 * The number of units a host runs at once: its cores.
 * @returns {number}
 */
function hostJobs() {
	return Math.max(1, os.availableParallelism());
}

/**
 * Serves slots on an address until the returned server closes.
 * @param {string|object} address net.Server listen target.
 * @param {number} slots Units allowed at once.
 * @returns {import('node:net').Server}
 */
function serveSlots(address, slots) {
	if (!Number.isSafeInteger(slots) || slots < 1)
		throw new Error('A positive slot count is required.');
	let free = slots;
	const waiting = [];
	const grant = () => {
		while (free > 0 && waiting.length > 0) {
			let longest = 0;
			for (let index = 1; index < waiting.length; index++)
				if (waiting[index].seconds > waiting[longest].seconds) longest = index;
			const [{ socket }] = waiting.splice(longest, 1);
			free -= 1;
			socket.granted = true;
			socket.write(GRANT);
		}
	};
	const server = net.createServer((socket) => {
		let request = '';
		socket.setEncoding('utf8');
		socket.on('data', (chunk) => {
			request += chunk;
			if (socket.queued || !request.includes('\n')) return;
			socket.queued = true;
			const seconds = Number(request.slice(0, request.indexOf('\n')));
			waiting.push({ socket, seconds: Number.isFinite(seconds) ? seconds : 0 });
			grant();
		});
		// A reset connection also emits close, which gives the slot back.
		socket.on('error', () => {});
		socket.on('close', () => {
			const index = waiting.findIndex((entry) => entry.socket === socket);
			if (index >= 0) waiting.splice(index, 1);
			if (!socket.granted) return;
			free += 1;
			grant();
		});
	});
	server.listen(address);
	return server;
}

/**
 * Starts a slot server in a child process that ends with this one.
 * @param {number} [slots] Units allowed at once.
 * @returns {{address: string, stop: () => void}}
 */
function startSlotServer(slots = hostJobs()) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-slots-'));
	const address =
		process.platform === 'win32'
			? `\\\\.\\pipe\\${path.basename(folder)}`
			: path.join(folder, 'slots.sock');
	const ready = path.join(folder, 'ready');
	const child = spawn(process.execPath, [__filename, address, String(slots), ready], {
		stdio: ['pipe', 'ignore', 'inherit'],
		windowsHide: true
	});
	child.unref();
	child.stdin.unref();
	const deadline = Date.now() + START_TIMEOUT_MS;
	const pause = new Int32Array(new SharedArrayBuffer(4));
	while (!fs.existsSync(ready)) {
		if (Date.now() > deadline) {
			child.kill();
			throw new Error('The job slot server did not start.');
		}
		Atomics.wait(pause, 0, 0, 10);
	}
	return {
		address,
		stop() {
			child.kill();
			fs.rmSync(folder, { recursive: true, force: true });
		}
	};
}

/**
 * Waits for a slot of the run's server; without one it is granted at once.
 * @param {number} seconds Expected duration of the unit, its priority.
 * @param {Record<string, string|undefined>} [environment] Where the address is read.
 * @returns {Promise<() => void>} Gives the slot back.
 */
function acquireSlot(seconds, environment = process.env) {
	const address = environment[ADDRESS_VARIABLE];
	if (!address) return Promise.resolve(() => {});
	return new Promise((resolve, reject) => {
		const socket = net.connect(address);
		let granted = false;
		socket.setEncoding('utf8');
		socket.on('connect', () => socket.write(`${seconds}\n`));
		socket.on('data', () => {
			if (granted) return;
			granted = true;
			resolve(() => socket.destroy());
		});
		socket.on('error', (error) => {
			if (!granted) reject(new Error(`The job slot server is unreachable: ${error.message}`));
		});
		socket.on('close', () => {
			if (!granted) reject(new Error('The job slot server closed before granting a slot.'));
		});
	});
}

/**
 * Runs units longest first, at most `jobs` at once and within the run's slots.
 * @template T
 * @param {{seconds: number, run: () => Promise<T>}[]} units Units of work.
 * @param {number} jobs Units this runner allows at once.
 * @param {Record<string, string|undefined>} [environment] Where the address is read.
 * @returns {Promise<T[]>} Results in the order of `units`.
 */
async function runPool(units, jobs, environment = process.env) {
	if (!Number.isSafeInteger(jobs) || jobs < 1) throw new Error('A positive job count is required.');
	const order = units
		.map((unit, index) => ({ unit, index }))
		.sort((a, b) => b.unit.seconds - a.unit.seconds || a.index - b.index);
	const results = new Array(units.length);
	let next = 0;
	const worker = async () => {
		while (next < order.length) {
			const { unit, index } = order[next++];
			const release = await acquireSlot(unit.seconds, environment);
			try {
				results[index] = await unit.run();
			} finally {
				release();
			}
		}
	};
	await Promise.all(Array.from({ length: Math.min(jobs, order.length) }, worker));
	return results;
}

if (require.main === module) {
	const [address, slots, ready] = process.argv.slice(2);
	const server = serveSlots(address, Number(slots));
	server.on('listening', () => fs.writeFileSync(ready, ''));
	server.on('error', (error) => {
		console.error(`job slots: ${error.message}`);
		process.exit(1);
	});
	// The parent holds the other end of stdin: its exit, however it dies, ends this.
	process.stdin.on('end', () => process.exit(0));
	process.stdin.on('error', () => process.exit(0));
	process.stdin.resume();
}

module.exports = { ADDRESS_VARIABLE, acquireSlot, hostJobs, runPool, serveSlots, startSlotServer };
