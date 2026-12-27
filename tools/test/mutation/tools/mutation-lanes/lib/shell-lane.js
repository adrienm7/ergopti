// tools/test/mutation/tools/mutation-lanes/lib/shell-lane.js

/**
 * ==============================================================================
 * MODULE: Shell Lane Over a Greeting
 * DESCRIPTION:
 * The smallest subject a shell lane can judge: a script that says hello, the
 * checks a test writes for it, and the lane opened on them.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import path from 'node:path';

import hostBash from '../../../../../lib/host/git-bash.cjs';
import { openShellLane } from '../../../../../mutation/shell-lane.cjs';
import { copyTree, repository } from './repository.js';

// The interpreter the checks of the sample start, as a literal of their language.
export const BASH = JSON.stringify(hostBash.bashExecutable());

export const skip =
	(process.platform !== 'linux' && 'the shell lane runs on Linux') ||
	(process.getuid() === 0 && 'the shell lane refuses root') ||
	(spawnSync('unshare', ['-Urmnp', '--fork', 'true']).status !== 0 && 'needs user namespaces');

export const SCRIPT = `#!/usr/bin/env bash
echo hello
`;
export const RUNS = '[ "$(bash install.sh)" = hello ]\n';

/** A lane over a planted repository, with what it printed. */
export async function withLane(checks, body, options = {}) {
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
