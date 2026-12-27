// tools/test/mutation/tools/mutation-lanes/process-tree.test.js

/**
 * ==============================================================================
 * MODULE: Ending a Test's Processes
 * DESCRIPTION:
 * Which processes are signaled, in what order, and what stops the kill. No
 * real signal is sent: process.kill and the process list are stand-ins, so no
 * fault here can reach a process of the host.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import tree from '../../../../mutation/process-tree.cjs';

const skip = process.platform === 'win32' && 'the stand-in commands are shell scripts';

/**
 * Runs stopTree on a pretend process table.
 * @param {string} commands Shell scripts by command name, put first on PATH.
 * @param {(id: number, name: string) => void} kill What a signal does.
 */
function stop(commands, { platform, kill = () => {} } = {}) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-tree-'));
	const real = { kill: process.kill, path: process.env.PATH, platform: process.platform };
	const sent = [];
	try {
		for (const [name, script] of Object.entries(commands))
			fs.writeFileSync(path.join(base, name), `#!/bin/sh\n${script}\n`, { mode: 0o755 });
		process.env.PATH = base;
		process.kill = (id, name) => {
			sent.push([id, name]);
			kill(id, name);
		};
		if (platform) Object.defineProperty(process, 'platform', { value: platform });
		tree.stopTree(4000);
		const file = path.join(base, 'said');
		return { sent, said: fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '' };
	} finally {
		process.kill = real.kill;
		process.env.PATH = real.path;
		Object.defineProperty(process, 'platform', { value: real.platform });
		fs.rmSync(base, { recursive: true, force: true });
	}
}

// 4001 and 4002 descend from 4000, 4003 from 4001; 5000 and 5001 do not.
const PS = `[ "$*" = "-A -o pid=,ppid=" ] || exit 3
printf '  4000     1\\n 4003  4001\\n 4001  4000\\n4002 4000\\n 5000 1\\n 5001 5000\\n\\n'`;

test('every descendant is frozen before any is killed, strangers untouched', { skip }, () => {
	const { sent } = stop({ ps: PS });
	assert.deepEqual(sent, [
		[-4000, 'SIGSTOP'],
		[4001, 'SIGSTOP'],
		[4002, 'SIGSTOP'],
		[4003, 'SIGSTOP'],
		[4001, 'SIGKILL'],
		[4002, 'SIGKILL'],
		[4003, 'SIGKILL'],
		[-4000, 'SIGKILL']
	]);
});

test('a process started while the others were frozen is found too', { skip }, () => {
	const late = `echo x >> "\${0%/*}/turns"
printf '4001 4000\\n'
[ "$(/usr/bin/wc -l < "\${0%/*}/turns")" -lt 2 ] || printf '4002 4001\\n'`;
	const { sent } = stop({ ps: late });
	assert.deepEqual(
		sent.filter(([, name]) => name === 'SIGSTOP').map(([id]) => id),
		[-4000, 4001, 4002]
	);
});

/** A kill refusing with one error code. */
const refusing = (code) => () => {
	throw Object.assign(new Error(code), { code });
};

test('a process already gone is no fault, any other refusal is', { skip }, () => {
	assert.doesNotThrow(() => stop({ ps: PS }, { kill: refusing('ESRCH') }));
	assert.throws(() => stop({ ps: PS }, { kill: refusing('EPERM') }), /EPERM/);
});

test('a process list that cannot be read stops the kill and says why', { skip }, () => {
	assert.throws(
		() => stop({ ps: 'echo no table >&2; exit 1' }),
		/ps cannot list the processes: no table/
	);
	assert.throws(() => stop({}), { code: 'ENOENT' });
});

test('a list longer than a default buffer is read whole', { skip }, () => {
	const long = `i=0
while [ $i -lt 40000 ]; do echo "900000 800000                                  "; i=$((i+1)); done
echo "4001 4000"`;
	const { sent } = stop({ ps: long });
	assert.ok(sent.some(([id]) => id === 4001));
});

test('Windows ends the tree with taskkill and signals nothing', { skip }, () => {
	const { sent, said } = stop(
		{ taskkill: 'echo "$*" > "${0%/*}/said"; exit 128' },
		{ platform: 'win32' }
	);
	assert.deepEqual(sent, []);
	assert.equal(said, '/T /F /PID 4000\n');
});

test('a row naming process 0 is never signaled: that is the group of the run', { skip }, () => {
	const { sent } = stop({ ps: "printf '0 4000\\n4001 4000\\n'" });
	assert.deepEqual(
		sent.map(([id]) => id),
		[-4000, 4001, 4001, -4000]
	);
});

test('a list past sixteen mebibytes is refused rather than read cut', { skip }, () => {
	const over = `/usr/bin/head -c ${16 * 1024 * 1024 + 1} /dev/zero | /usr/bin/tr '\\0' ' '`;
	assert.throws(() => stop({ ps: over }), { code: 'ENOBUFS' });
});
