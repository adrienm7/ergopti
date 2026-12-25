// tools/test/lib/behaviour-folders.cjs

/**
 * ==============================================================================
 * MODULE: Behaviour Test Folders
 * DESCRIPTION:
 * Runs every test file of some folders under Node's test runner, and fails when
 * a folder holds fewer files than it did: a moved folder would otherwise pass
 * with nothing run.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');

/**
 * Runs the folders' test files and exits with the runner's status.
 * @param {{glob: string, atLeast: number}[]} folders Repository-relative globs.
 */
function runFolders(folders) {
	const files = folders.flatMap(({ glob, atLeast }) => {
		const found = fs.globSync(glob, { cwd: repoPaths.REPO_ROOT }).sort();
		if (found.length < atLeast)
			throw new Error(`${glob}: ${found.length} test file(s), at least ${atLeast} expected`);
		return found;
	});
	const run = spawnSync(process.execPath, ['--test', '--test-reporter=dot', ...files], {
		cwd: repoPaths.REPO_ROOT,
		stdio: 'inherit'
	});
	if (run.error) throw run.error;
	process.exit(run.status ?? 1);
}

module.exports = { runFolders };
