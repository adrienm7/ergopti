// tools/test/mutation/tools/mutation-lanes/shell-lane-guard.test.js

/**
 * ==============================================================================
 * MODULE: Guard and Limits of the Shell Lane
 * DESCRIPTION:
 * What refuses a host, what a stopped script looks like to a check, how long a
 * check may run and what one run leaves for the next.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import hostBash from '../../../../lib/host/git-bash.cjs';
import { openShellLane } from '../../../../mutation/shell-lane.cjs';
import { write } from './lib/repository.js';
import { RUNS, SCRIPT, skip, withLane } from './lib/shell-lane.js';

const { bashExecutable } = hostBash;
const CHECK = 'checks/test-run.sh';
const where = (name) =>
	spawnSync(bashExecutable(), ['-c', `command -v ${name}`], { encoding: 'utf8' }).stdout.trim();

/** A lane that is refused before it reads anything. */
const refused = () => openShellLane({ files: [], roots: [os.tmpdir()] });

/** Runs a body with one property of `process` replaced. */
async function pretending(name, value, body) {
	const real = Object.getOwnPropertyDescriptor(process, name);
	Object.defineProperty(process, name, { value, configurable: true, writable: true });
	try {
		await body();
	} finally {
		Object.defineProperty(process, name, real);
	}
}

test('a host that is not Linux, or root, runs no mutant', { skip }, async () => {
	const reason = /the shell lane runs as a normal user on Linux: a mutant must not run as root/;
	await pretending('platform', 'darwin', () => assert.rejects(refused(), reason));
	await pretending(
		'getuid',
		() => 0,
		() => assert.rejects(refused(), reason)
	);
});

test('a host where the guard cannot be made says what failed', { skip }, async () => {
	const bin = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bin-'));
	const saved = process.env.PATH;
	const tools = ['unshare', 'bash', 'true'].map((name) => [name, where(name) || `/bin/${name}`]);
	try {
		for (const [name, real] of tools) fs.symlinkSync(real, path.join(bin, name));
		process.env.PATH = bin;
		await assert.rejects(
			refused(),
			/the shell lane needs unprivileged namespaces and iproute2: guard: line \d+: ip: /
		);
	} finally {
		process.env.PATH = saved;
		fs.rmSync(bin, { recursive: true, force: true });
	}
});

test('the commands that refuse are executable by every user', { skip }, () =>
	withLane({ [CHECK]: RUNS }, ({ lane }) => {
		for (const name of ['systemctl', 'sudo'])
			assert.equal(fs.statSync(path.join(lane.barred, name)).mode & 0o111, 0o111, name);
	})
);

test('a lane opens again over the same copies', { skip }, () =>
	withLane({ [CHECK]: RUNS }, async ({ root, source }) => {
		const log = console.log;
		console.log = () => {};
		try {
			const again = await openShellLane({
				tree: source,
				files: ['install.sh', CHECK],
				roots: [root],
				tests: (file) => file === CHECK,
				mutated: ['install.sh'],
				each: async (items, job) => {
					for (const item of items) await job(item, 0);
				}
			});
			assert.deepEqual(again.select(['install.sh']), [CHECK]);
		} finally {
			console.log = log;
		}
	})
);

test('a script without an interpreter line stops before its first command', { skip }, () =>
	withLane({ 'install.sh': '# greets\necho hello\n', [CHECK]: RUNS }, ({ lane }) =>
		assert.deepEqual(lane.select(['install.sh']), [CHECK])
	)
);

test('a stopped script keeps its interpreter line first and ends with status 97', { skip }, () =>
	withLane(
		{
			[CHECK]: `[ "$(head -n 1 install.sh)" = '#!/usr/bin/env bash' ] || exit 0
status=0; bash install.sh >/dev/null || status=$?
[ "$status" != 97 ]
`
		},
		({ lane }) => assert.deepEqual(lane.select(['install.sh']), [CHECK])
	)
);

test('the script is put back once it was probed, and each check starts clean', { skip }, () =>
	withLane(
		{
			'checks/test-first.sh': `touch left\n${RUNS}`,
			'checks/test-second.sh': `[ ! -e left ] || exit 1\n${RUNS}`
		},
		({ lane, root }) => {
			assert.equal(fs.readFileSync(path.join(root, 'install.sh'), 'utf8'), SCRIPT);
			assert.deepEqual([...lane.select(['install.sh'])].sort(), [
				'checks/test-first.sh',
				'checks/test-second.sh'
			]);
		}
	)
);

test('a check gets twenty seconds at least, fifteen minutes unmutated', { skip }, async () => {
	const delays = [];
	const real = globalThis.setTimeout;
	globalThis.setTimeout = (body, delay, ...rest) => {
		delays.push(delay);
		return real(body, delay, ...rest);
	};
	try {
		await withLane({ [CHECK]: RUNS }, ({ lane }) => {
			assert.equal(lane.limits.get(CHECK).limit, 20000);
			assert.deepEqual(delays, [900000, 20000]);
		});
	} finally {
		globalThis.setTimeout = real;
	}
});

test('a check past its time is ended at once, with all it started', { skip }, () =>
	withLane({ [CHECK]: RUNS }, async ({ lane, root }) => {
		write(root, { 'install.sh': 'sleep 30\n' });
		const started = Date.now();
		assert.equal((await lane.run(0, CHECK, 1000)).timedOut, true);
		assert.ok(Date.now() - started < 15000);
	})
);

test('a check that prints much is not held up by it', { skip }, () =>
	withLane({ [CHECK]: RUNS }, async ({ lane, root }) => {
		write(root, { [CHECK]: `head -c 4000000 /dev/zero\n${RUNS}` });
		const { status, timedOut } = await lane.run(0, CHECK, 10000);
		assert.deepEqual({ status, timedOut }, { status: 0, timedOut: false });
	})
);

test('a check that cannot be ended is a fault of the run, not a verdict', { skip }, () =>
	withLane({ [CHECK]: RUNS }, async ({ lane }) => {
		let timer;
		const fault = new Promise((resolve) => {
			process.setUncaughtExceptionCaptureCallback(resolve);
			timer = setTimeout(resolve, 10000);
		});
		const kill = process.kill;
		process.kill = () => {
			throw Object.assign(new Error('refused'), { code: 'EPERM' });
		};
		try {
			lane.run(0, CHECK, 20000);
			assert.equal((await fault)?.code, 'EPERM');
		} finally {
			clearTimeout(timer);
			process.kill = kill;
			process.setUncaughtExceptionCaptureCallback(null);
		}
	})
);
