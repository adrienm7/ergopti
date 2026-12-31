// tools/test/lib/linux-acceptance-diagnostics.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Of The Linux Acceptances
 * DESCRIPTION:
 * Runs the tests of what the hand-started Linux acceptances print when they fail:
 * the phases they reached, and never a private text. Each test takes the source of
 * an acceptance and runs only the functions it holds, so none needs a desktop, a
 * device or a model.
 *
 * FEATURES & RATIONALE:
 * 1. Three of the four were started by nothing, not even CI: every one is listed here.
 * 2. The number of tests is part of the contract, so a test that is lost, skipped or
 *    no longer found is red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const repoPaths = require('../../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('./hang-bound.cjs');

const HARDWARE = ['ergoptia.linux', 'tests', 'hardware'];
const OLLAMA = repoPaths.abs(...HARDWARE, 'ai', 'run_ollama_runtime_acceptance.py');
const OLLAMA_LUA = repoPaths.abs(...HARDWARE, 'ai', 'run_ollama_runtime_acceptance.lua');
const WINDOWS = repoPaths.abs(...HARDWARE, 'core', 'run_window_switch_receipts.py');

/** Each test, how many it holds, and its options; `scratch` is a folder of its own. */
const DIAGNOSTICS = [
	{
		file: 'test-linux-runtime-acceptance-diagnostics.py',
		tests: 15,
		options: () => ['--source', OLLAMA, '--repository', repoPaths.REPO_ROOT]
	},
	{
		file: 'test-linux-runtime-boundary-diagnostics.py',
		tests: 10,
		options: (scratch) => ['--source', OLLAMA, '--receipt', path.join(scratch, 'receipt.json')]
	},
	{
		file: 'test-linux-runtime-checkpoint-flush.py',
		tests: 7,
		options: (scratch) => [
			...['--source', OLLAMA_LUA, '--diagnostics-source', OLLAMA, '--lua', 'luajit'],
			...['--temporary-root', scratch, '--receipt', path.join(scratch, 'receipt.json')]
		]
	},
	{
		file: 'test-linux-window-visible-search-diagnostics.py',
		tests: 13,
		options: (scratch) => ['--source', WINDOWS, '--receipt', path.join(scratch, 'receipt.json')]
	}
];

/** Runs one test and holds it to its number of tests. */
function runDiagnostic({ file, tests, options }) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'linux-diagnostics-'));
	try {
		const program = repoPaths.abs('tools.test', file);
		const run = spawnSync('python3', ['--', program, ...options(scratch)], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.ifError(run.error);
		assert.equal(run.status, 0, `${file}: ${run.stderr || run.stdout}`);
		assert.match(run.stderr, new RegExp(`^Ran ${tests} tests in `, 'm'), file);
		assert.match(run.stderr, /^OK$/m, `${file}: nothing is skipped`);
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

/** Runs them all on Linux, the host of the acceptances. */
function checkAcceptanceDiagnostics() {
	if (process.platform !== 'linux') {
		console.log('[DEFERRED] The diagnostics of the Linux acceptances require a Linux host.');
		return;
	}
	for (const diagnostic of DIAGNOSTICS) runDiagnostic(diagnostic);
	const total = DIAGNOSTICS.reduce((sum, { tests }) => sum + tests, 0);
	console.log(`PASS: Diagnostics of the Linux acceptances: ${total} tests.`);
}

module.exports = { checkAcceptanceDiagnostics };
