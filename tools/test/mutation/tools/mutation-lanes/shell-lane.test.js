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

import hostBash from '../../../../lib/host/git-bash.cjs';
import { openShellLane } from '../../../../mutation/shell-lane.cjs';
import { copyTree, repository, write } from './lib/repository.js';

// The interpreter the checks of the sample start, as a literal of their language.
const BASH = JSON.stringify(hostBash.bashExecutable());

const skip =
	(process.platform !== 'linux' && 'the shell lane runs on Linux') ||
	(process.getuid() === 0 && 'the shell lane refuses root') ||
	(spawnSync('unshare', ['-Urmnp', '--fork', 'true']).status !== 0 && 'needs user namespaces');

const SCRIPT = `#!/usr/bin/env bash
echo hello
`;
const RUNS = '[ "$(bash install.sh)" = hello ]\n';

/** A lane over a planted repository, with what it printed. */
async function withLane(checks, body, options = {}) {
	const files = { 'install.sh': SCRIPT, ...checks };
	const made = repository(files);
	const root = copyTree(made.source, path.join(made.base, 'w0'));
	const said = [];
	const log = console.log;
	try {
		console.log = (text) => said.push(text);
		const lane = await openShellLane({
			tree: made.source,
			files: Object.keys(files),
			roots: [root],
			tests: (file) => file.startsWith('checks/'),
			mutated: ['install.sh'],
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			},
			...options
		});
		console.log = log;
		await body({ lane, said, root, ...made });
	} finally {
		console.log = log;
		made.dispose();
	}
}

const mutate = (root, text) => write(root, { 'install.sh': text });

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
			mutate(root, 'exit 1\n');
			assert.deepEqual(await lane.judge(0, found), { state: 'killed', tests: [found[0]] });
			assert.equal(fs.readFileSync(path.join(root, 'install.sh'), 'utf8'), SCRIPT);
			assert.deepEqual(await lane.judge(0, found), { state: 'survived', tests: found });
		}
	)
);

test('a check that hangs on a mutant is a timeout', { skip }, () =>
	withLane(
		{ 'checks/test-run.sh': RUNS },
		async ({ lane, root }) => {
			mutate(root, 'sleep 30\n');
			lane.limits.get('checks/test-run.sh').limit = 3000;
			assert.deepEqual(await lane.judge(0, ['checks/test-run.sh']), {
				state: 'timeout',
				tests: ['checks/test-run.sh']
			});
		},
		{ minTimeoutMs: 20000 }
	)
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
done
[ -z "\${NODE_OPTIONS}" ]
${RUNS}`
		},
		({ lane }) => assert.deepEqual(lane.select(['install.sh']), ['checks/test-barred.sh'])
	)
);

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
