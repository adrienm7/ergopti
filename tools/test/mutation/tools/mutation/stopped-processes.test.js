// tools/test/mutation/tools/mutation/stopped-processes.test.js

/**
 * ==============================================================================
 * MODULE: Processes of a Stopped Test
 * DESCRIPTION:
 * A test stopped for its time may have started a process in a group of its own.
 * Ending the test's group leaves it running, loading the host for the rest of
 * the run, so each lane ends the descendants too.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { isolatedGitEnv } from '../../../lib/isolated-git-env.cjs';
import { run } from '../../../../mutation/lua-lane.cjs';
import { NodeSandbox } from '../../../../mutation/node-sandbox.cjs';
import { pythonExecutable } from '../../../../lib/host/python.cjs';

const MUTATION = fileURLToPath(new URL('../../../../mutation/', import.meta.url));
const windows = process.platform === 'win32' && 'the lanes end process groups';
const LIMIT_MS = 2000;

/** A script that starts a detached sleeper, writes its id, then never ends. */
const stuck = (marker) => `const { spawn } = require('node:child_process');
const sleeper = spawn(process.execPath, ['-e', 'setTimeout(() => {}, 60000)'], {
	detached: true,
	stdio: 'ignore'
});
require('node:fs').writeFileSync(${JSON.stringify(marker)}, String(sleeper.pid));
setInterval(() => {}, 1000);
`;

/** Whether a process still runs; one not yet collected by its parent does not. */
function runs(pid) {
	const listed = spawnSync('ps', ['-o', 'stat=', '-p', String(pid)], { encoding: 'utf8' });
	return listed.stdout.trim() !== '' && !listed.stdout.trim().startsWith('Z');
}

/** Waits for a killed process to leave the table. */
async function gone(pid) {
	for (let attempt = 0; attempt < 100 && runs(pid); attempt += 1)
		await new Promise((resolve) => setTimeout(resolve, 20));
	return !runs(pid);
}

/** Runs a body in a temporary folder, then ends the sleeper whatever happened. */
async function withMarker(body) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-stopped-'));
	const marker = path.join(base, 'sleeper');
	try {
		await body(base, marker);
		const pid = Number(fs.readFileSync(marker, 'utf8'));
		assert.equal(await gone(pid), true, `process ${pid} still runs`);
	} finally {
		if (fs.existsSync(marker)) {
			const pid = Number(fs.readFileSync(marker, 'utf8'));
			if (runs(pid)) process.kill(pid, 'SIGKILL');
		}
		fs.rmSync(base, { recursive: true, force: true });
	}
}

test('a Node check stopped for its time leaves no process', { skip: windows }, () =>
	withMarker(async (base, marker) => {
		const source = path.join(base, 'real');
		const copy = path.join(base, 'copy');
		fs.mkdirSync(source);
		fs.writeFileSync(path.join(source, 'stuck.cjs'), stuck(marker));
		const git = (...args) =>
			execFileSync('git', args, { cwd: source, env: isolatedGitEnv(), stdio: 'ignore' });
		git('init', '-q');
		git('add', '-A');
		git('-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-q', '-m', 'sample');
		fs.cpSync(source, copy, { recursive: true, filter: (name) => path.basename(name) !== '.git' });
		const { timedOut } = await new NodeSandbox(source, copy).run(['stuck.cjs'], {}, LIMIT_MS);
		assert.equal(timedOut, true);
	})
);

test('a Lua or Go run stopped for its time leaves no process', { skip: windows }, () =>
	withMarker(async (base, marker) => {
		const script = path.join(base, 'stuck.cjs');
		fs.writeFileSync(script, stuck(marker));
		const { timedOut } = await run(process.execPath, [script], {
			cwd: base,
			timeoutMs: LIMIT_MS
		});
		assert.equal(timedOut, true);
	})
);

test('a Python test stopped for its time leaves no process', { skip: windows }, () =>
	withMarker(async (base, marker) => {
		const script = `import os, subprocess, sys, time
sys.path.insert(0, sys.argv[1])
import python_server

def stuck():
    sleeper = subprocess.Popen(["sleep", "60"], start_new_session=True)
    with open(sys.argv[2], "w") as told:
        told.write(str(sleeper.pid))
    time.sleep(60)

pid = python_server.fork_session(stuck)
while not os.path.exists(sys.argv[2]) or not os.path.getsize(sys.argv[2]):
    time.sleep(0.02)
python_server.end_session(pid)
os.waitpid(pid, 0)
`;
		const file = path.join(base, 'drive.py');
		fs.writeFileSync(file, script);
		execFileSync(pythonExecutable(), [file, MUTATION, marker], { timeout: 20000 });
	})
);
