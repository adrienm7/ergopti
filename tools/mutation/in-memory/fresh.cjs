// tools/mutation/in-memory/fresh.cjs

/**
 * ==============================================================================
 * MODULE: One Mutant in Processes of Its Own
 * DESCRIPTION:
 * Runs test files with node:test on a given text of one source, as CI does but
 * for that text.
 *
 * FEATURES & RATIONALE:
 * 1. Slow and without doubt: nothing an earlier mutant left can turn a test red.
 *    It judges the sources whose tests evaluate them once, and settles every
 *    kill the shared processes cannot vouch for.
 * 2. A mutant that loops forever is ended with all it started: the runner starts
 *    a process per test file, which would go on alone. An end of this program
 *    ends them too.
 * 3. Green is said by the exit code of node:test. A run its limit ends is red, as
 *    a test that hangs is: the caller has seen the same files green in time.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { stopTree } = require('../process-tree.cjs');

const HOOK = path.join(__dirname, 'hook.cjs');
const LIMIT_MS = 180000;
const FIRST_RED = /^\s*not ok \d+ - (.*)$/m;

const running = new Set();
process.on('exit', () => running.forEach(stopTree));

/**
 * Whether test files are red on a text of a source.
 * @param {{root: string, file: string}} source Absolute root, repository-relative file.
 * @param {string} text The text served for that file.
 * @param {string[]} tests Repository-relative test files.
 * @param {number} [limitMs] The time after which the run is ended.
 * @returns {Promise<{red: boolean, by: string}>} The first red test, or how the run ended.
 */
function runFresh({ root, file }, text, tests, limitMs = LIMIT_MS) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-in-memory-'));
	const served = path.join(folder, 'text');
	fs.writeFileSync(served, text);
	const env = {
		...process.env,
		NODE_OPTIONS: `--require ${JSON.stringify(HOOK)}`,
		ERGOPTI_IN_MEMORY_FILE: path.join(root, file),
		ERGOPTI_IN_MEMORY_TEXT: served
	};
	// Set by a node:test this run may be under, it would change what the child prints.
	delete env.NODE_TEST_CONTEXT;
	return new Promise((resolve, reject) => {
		const child = spawn(process.execPath, ['--test', '--test-reporter=tap', ...tests], {
			cwd: root,
			env,
			detached: true,
			stdio: ['ignore', 'pipe', 'ignore']
		});
		let said = '';
		running.add(child.pid);
		const timer = setTimeout(() => stopTree(child.pid), limitMs);
		child.stdout.on('data', (part) => (said += part));
		child.once('error', (error) => {
			clearTimeout(timer);
			reject(error);
		});
		child.once('close', (code, signal) => {
			clearTimeout(timer);
			running.delete(child.pid);
			fs.rmSync(folder, { recursive: true, force: true });
			const named = FIRST_RED.exec(said);
			resolve({ red: code !== 0, by: named ? named[1] : `ended by ${signal || code}` });
		});
	});
}

module.exports = { runFresh };
