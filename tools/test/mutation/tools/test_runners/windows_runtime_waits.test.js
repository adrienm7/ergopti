// tools/test/mutation/tools/test_runners/windows_runtime_waits.test.js

/**
 * ==============================================================================
 * MODULE: The Waits And The Leftovers Of The Windows Runtime
 * DESCRIPTION:
 * How often a receipt is looked for and which refusals of Windows are waited out,
 * how a profile Windows still holds is removed, and the errors that are not hidden.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';
import { named, windows } from './lib/windows_host.js';

const RECEIPT = '/receipt';

/** The runtime on a clock that runs as fast as it is asked; read() gives the receipt. */
function clocked({ read, net, uptime = 9.9999 } = {}) {
	const slept = [];
	let time = 1000;
	const { exports } = load(tool('test', 'lib', 'windows-owned-runtime.cjs'), {
		extra: '\nmodule.exports = { ...module.exports, freePort };',
		globals: {
			Date: { now: () => time },
			setTimeout(job, ms) {
				slept.push(ms);
				time += ms;
				setImmediate(job);
			}
		},
		fakes: {
			fs: {
				...fs,
				existsSync: () => true,
				readFileSync: (file) => (file === RECEIPT ? read() : 'x')
			},
			child_process: {},
			'node:os': { uptime: () => uptime },
			'node:net': net,
			'./script-assembly.cjs': {}
		}
	});
	return { ...exports, slept };
}
const running = { receiptPath: RECEIPT, finished: new Promise(() => {}) };
const refused = (code) => Object.assign(new Error(code), { code });

test('a receipt is looked for twenty times a second, until the very end', async () => {
	const { waitForReceipt, slept } = clocked({ read: () => Buffer.from('half') });
	assert.equal(await waitForReceipt(running, 200), null);
	assert.deepEqual(slept, [50, 50, 50, 50]);
});

test('a receipt the launcher still holds is waited for, another refusal is not', async () => {
	const answers = [refused('EBUSY'), refused('EPERM'), Buffer.from('{"a":1}\n')];
	const world = clocked({
		read() {
			const answer = answers.shift();
			if (answer instanceof Error) throw answer;
			return answer;
		}
	});
	assert.deepEqual((await world.waitForReceipt(running, 1000)).receipt, { a: 1 });
	assert.equal(world.slept.length, 2);
	const denied = clocked({
		read() {
			throw refused('EACCES');
		}
	});
	await assert.rejects(denied.waitForReceipt(running, 1000), { code: 'EACCES' });
});

test('the deadline of a launch counts from two seconds ago', () => {
	const { launcherArguments } = clocked();
	const timings = {};
	const args = launcherArguments({}, { timings });
	assert.equal(named(args).StartedTick, '7999');
});

test('a loopback without a free port is an error', async () => {
	const net = {
		createServer() {
			const server = new EventEmitter();
			server.listen = () => {
				assert.equal(server.listenerCount('error'), 1, 'an error of the host is heard');
				server.emit('error', new Error('EMFILE'));
			};
			return server;
		}
	};
	await assert.rejects(clocked({ net }).freePort(), /EMFILE/);
});

test('the module path of PowerShell is replaced however it is written', (t) => {
	const { runtime } = windows(t, { env: { PSMODULEPATH: 'mine' } });
	assert.ok(!('PSMODULEPATH' in runtime.scrubbedEnvironment()));
});

test('a stop is an empty file', async (t) => {
	const { runtime, root, hosts } = windows(t);
	const run = runtime.startHosted({ work: root }, 'c');
	const { StopPath } = named(hosts[0].args.slice(7));
	const stop = run.stop();
	assert.equal(fs.readFileSync(StopPath, 'utf8'), '');
	hosts[0].child.emit('exit', 0);
	await stop;
});

test('a profile Windows still holds is removed with patience, twice without harm', (t) => {
	const removed = [];
	const { runtime, local } = windows(t, {
		answer: () => ({ status: 1, stderr: 'refused' }),
		removes: (...given) => removed.push(given)
	});
	const release = path.join(local, 'mine');
	fs.mkdirSync(release);
	assert.throws(() => runtime.createProfile({ releaseDirectory: release }), /refused/);
	const options = { recursive: true, force: true, maxRetries: 10, retryDelay: 200 };
	assert.deepEqual(
		removed.map(([, given]) => given),
		[options, options]
	);
});
