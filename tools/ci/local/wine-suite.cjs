// tools/ci/local/wine-suite.cjs

/**
 * ==============================================================================
 * MODULE: The Windows Suite In Place Of Its Rows
 * DESCRIPTION:
 * The rows of the Windows unit tests need a real Windows, and the pre-push hook
 * only runs the files near a change. ci:local runs every one of them under Wine,
 * on a copy of the commit under test.
 *
 * FEATURES & RATIONALE:
 * 1. It replaces nothing: the rows stay "not run here", because some tests are
 *    impossible under Wine (ahk-wine-ledger.json). A red one is a red all the same.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const repoPaths = require('#paths');
const { isolatedGitEnv } = require('../../test/lib/isolated-git-env.cjs');
const { STATE } = require('./pipeline.cjs');

/** Named as the jobs of the workflows are: caller/job. */
const ID = 'windows/wine-suite';
/** The job whose rows it runs. */
const ROWS = /^windows\/test-ahk(?:\/|$)/;

/** Whether a run asks for it: by name, or because the CI would start those rows. */
function isWineSuiteWanted(only, entries) {
	if (only) return only.test(ID);
	return entries.some(({ id, state }) => ROWS.test(id) && state === STATE.notHere);
}

/** Runs a command with its output in the log of the job; its exit code. */
const run = (log, cwd, program, ...args) =>
	new Promise((resolve, reject) => {
		const child = spawn(program, args, {
			cwd,
			env: isolatedGitEnv(),
			stdio: ['ignore', log, log]
		});
		child.on('error', reject);
		child.on('exit', (code) => resolve(code ?? 1));
	});

/**
 * The task of the suite, for what runs the jobs of the workflows.
 * @param {string} head The commit under test.
 * @returns {object}
 */
function wineSuite(head) {
	const root = repoPaths.REPO_ROOT;
	return {
		id: ID,
		title: 'Windows / Every unit test under Wine (beside its rows)',
		followers: 0,
		async onHost({ folder, log }) {
			const work = path.join(folder, 'work');
			const ended = (failed) => ({
				result: failed ? 'failure' : 'success',
				outputs: {},
				notHere: [],
				failed: failed ? [failed] : []
			});
			for (const command of [
				['clone', '--quiet', '--shared', '--no-checkout', root, work],
				['-C', work, 'checkout', '--quiet', '--detach', head]
			])
				if ((await run(log, root, 'git', ...command)) !== 0) return ended('Copy the commit');
			fs.symlinkSync(path.join(root, 'node_modules'), path.join(work, 'node_modules'), 'dir');
			const suite = repoPaths.rel('tools.test', 'run-ahk-wine-suite.cjs');
			const code = await run(log, work, process.execPath, suite, '--all');
			return ended(code === 0 ? null : 'Run the whole suite');
		}
	};
}

module.exports = { ID, isWineSuiteWanted, wineSuite };
