// tools/test/mutation/tools/mutation-lanes/shell-lane.test.js

/**
 * ==============================================================================
 * MODULE: Shell Lane Runs
 * DESCRIPTION:
 * Which checks are proven to run a script, in what order, and what a mutant's
 * run says. A mutated script must not reach the services of the host, and a
 * check that hangs is stopped.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { write } from './lib/repository.js';
import { BASH, RUNS, SCRIPT, skip, withLane } from './lib/shell-lane.js';

/** Judges the script replaced by this text, as a run does. */
const judge = (lane, root, text, checks) => {
	write(root, { 'install.sh': text });
	const whole = { start: 0, end: SCRIPT.length, replacement: text };
	return lane.judge(0, checks, undefined, { file: 'install.sh', source: SCRIPT, ...whole });
};

test('checks of every kind judge, the quickest first', { skip }, () =>
	withLane(
		{
			'checks/test-slow.sh': `sleep 1\n${RUNS}`,
			'checks/test-node.cjs': `require('node:child_process').execFileSync(${BASH}, ['install.sh']);\n`,
			'checks/test-py.py': `import subprocess\nsubprocess.run([${BASH}, "install.sh"], check=True)\n`,
			'checks/test-other.sh': 'true # install.sh\n'
		},
		async ({ lane, said, root }) => {
			const found = lane.select(['install.sh']);
			assert.deepEqual([...found].sort(), [
				'checks/test-node.cjs',
				'checks/test-py.py',
				'checks/test-slow.sh'
			]);
			assert.equal(found.at(-1), 'checks/test-slow.sh');
			assert.deepEqual(said, ['  install.sh: 3 check(s) run it']);
			assert.deepEqual(lane.select(['other.sh']), []);
			assert.match(lane.hashOf('checks/test-slow.sh'), /^[0-9a-f]{16}$/);
			assert.deepEqual(await judge(lane, root, 'exit 1\n', found), {
				state: 'killed',
				tests: [found[0]]
			});
			assert.equal(fs.readFileSync(path.join(root, 'install.sh'), 'utf8'), SCRIPT);
			assert.deepEqual(await lane.judge(0, found), { state: 'survived', tests: found });
		}
	)
);

test('a check that hangs on a mutant is a timeout', { skip }, () =>
	withLane(
		{ 'checks/test-run.sh': RUNS },
		async ({ lane, root }) => {
			lane.limits.get('checks/test-run.sh').limit = 3000;
			assert.deepEqual(await judge(lane, root, 'sleep 30\n', ['checks/test-run.sh']), {
				state: 'timeout',
				tests: ['checks/test-run.sh']
			});
		},
		{ minTimeoutMs: 20000 }
	)
);

test('a check that fails once and then passes kills nothing', { skip }, () =>
	withLane({ 'checks/test-once.sh': RUNS }, async ({ lane, root }) => {
		const first = lane.run.bind(lane);
		const answers = [{ status: 1 }, { status: 0 }];
		const seen = [];
		lane.run = async (worker, file, limit) => {
			seen.push(fs.readFileSync(path.join(root, 'install.sh'), 'utf8'));
			return answers.shift() ?? first(worker, file, limit);
		};
		const checks = ['checks/test-once.sh'];
		assert.deepEqual(await judge(lane, root, 'exit 1\n', checks), {
			state: 'survived',
			tests: checks
		});
		assert.deepEqual(seen, ['exit 1\n', 'exit 1\n'], 'the mutant is there both times');
	})
);

test('the time a check may take grows with its own, never below the floor', { skip }, () =>
	withLane(
		{ 'checks/test-run.sh': `sleep 1\n${RUNS}` },
		({ lane }) => {
			const { ms, limit } = lane.limits.get('checks/test-run.sh');
			assert.ok(ms >= 1000);
			assert.equal(limit, ms * 5);
		},
		{ minTimeoutMs: 100 }
	)
);

test('the commands acting on the machine refuse, ahead of the real ones', { skip }, () =>
	withLane(
		{
			'checks/test-barred.sh': `for name in systemctl udevadm loginctl sudo pkexec; do
	status=0; said="$("$name" reboot 2>&1)" || status=$?
	[ "$status" = 126 ] || exit 1
	[ "$said" = "mutation: $name is not available" ] || exit 1
	status=0; "$name" --root=/tmp/x >/dev/null 2>&1 || status=$?
	[ "$name" = systemctl ] || [ "$status" = 126 ] || exit 1
done
[ -z "\${NODE_OPTIONS}" ] || exit 1
${RUNS}`
		},
		({ lane }) => assert.deepEqual(lane.select(['install.sh']), ['checks/test-barred.sh'])
	)
);

test('a check names a script by its text read as UTF-8', { skip }, () => {
	// A byte that is no UTF-8 reads as the replacement character, as it does in a
	// script's name: compared as raw bytes, this check would name nothing.
	const name = 'odd\uFFFD.sh';
	const check = Buffer.concat([
		Buffer.from('# odd'),
		Buffer.from([0xff]),
		Buffer.from('.sh\n[ "$(bash odd*.sh)" = hello ]\n')
	]);
	return withLane(
		{ [name]: SCRIPT, 'checks/test-odd.sh': check },
		({ lane }) => assert.deepEqual(lane.select([name]), ['checks/test-odd.sh']),
		{ mutated: [name] }
	);
});

test('a lane no check names, or none green, is refused', { skip }, async () => {
	await assert.rejects(
		withLane({ 'checks/test-run.sh': 'true\n' }, () => {}),
		/no check of the shell lane names a mutated script/
	);
	await assert.rejects(
		withLane({ 'checks/test-run.sh': 'false # install.sh\n' }, () => {}),
		/no check of the shell lane is green/
	);
});

test('a check that cannot be started is refused, its time limit dropped', { skip }, () =>
	withLane({ 'checks/test-run.sh': RUNS }, async ({ lane, root }) => {
		fs.rmSync(root, { recursive: true });
		await assert.rejects(lane.run(0, 'checks/test-run.sh', 200), { code: 'ENOENT' });
		await new Promise((resolve) => setTimeout(resolve, 600));
	})
);

// Bash refuses this short form, zsh reads it.
const ZSH_ONLY = 'if [[ -n $1 ]] { echo hello }\n';
const zsh = spawnSync('zsh', ['-c', 'true']).status === 0;

test(
	'a script is read by the shell its first line names',
	{ skip: skip || (!zsh && 'needs zsh') },
	() =>
		withLane({ 'checks/test-run.sh': RUNS }, ({ lane }) => {
			const read = (first, body) => lane.loads([`${first}\n${body}`])[0];
			for (const first of ['#!/bin/zsh', '#!/usr/bin/env zsh', '#! /bin/zsh -f']) {
				assert.equal(read(first, ZSH_ONLY), true, first);
				assert.equal(read(first, 'if true; then\n'), false, first);
			}
			for (const first of [
				'#!/bin/bash',
				'#!/usr/bin/env bash',
				'#!/bin/sh',
				'# zsh',
				'#!/bin/zshoo'
			])
				assert.equal(read(first, ZSH_ONLY), false, first);
		})
);

test('a shell the host does not have is an error, not an invalid mutant', { skip }, () =>
	withLane({ 'checks/test-run.sh': RUNS }, ({ lane }) => {
		const PATH = process.env.PATH;
		try {
			process.env.PATH = '/nowhere';
			assert.throws(() => lane.loads(['#!/bin/zsh\ntrue\n']), /needs zsh to read this script/);
		} finally {
			process.env.PATH = PATH;
		}
	})
);
