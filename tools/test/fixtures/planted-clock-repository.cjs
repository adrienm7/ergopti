// tools/test/fixtures/planted-clock-repository.cjs

/**
 * ==============================================================================
 * MODULE: Planted Clock Repository
 * DESCRIPTION:
 * Commits one small file at each input and loader path of the clock receiver in
 * a temporary Git repository, and answers the original source inventory the
 * receiver asks the other reader for, so its own checks run in a moment.
 *
 * FEATURES & RATIONALE:
 * 1. `git.answer` rewrites what Git prints for one cat-file batch, the only way
 *    to hand the receiver a damaged frame.
 * ==============================================================================
 */

'use strict';

require('../lib/isolated-git-env.cjs').isolateProcessGitEnv();
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const git = { answer: null };
const original = childProcess.execFileSync;
childProcess.execFileSync = (file, args, options) => {
	const output = original(file, args, options);
	return git.answer && args.includes('cat-file') ? git.answer(output) : output;
};
const base = require('../../diagnostics/macos/xctest/native_pac_source_evidence.cjs');
// The receiver keeps the function it loaded with: load it again, after the wrapper.
delete require.cache[require.resolve('../../ci/verdicts/native_http_clock_evidence.cjs')];
const evidence = require('../../ci/verdicts/native_http_clock_evidence.cjs');
const { sha } = require('./planted-clock-evidence.cjs');

const ORIGINAL = 'original/inventory.txt';

const run = (repository, ...args) =>
	original('git', ['-c', 'core.hooksPath=/dev/null', ...args], { cwd: repository, stdio: 'pipe' })
		.toString()
		.trim();

/** Writes one file of the planted checkout. */
function put(repository, relative, content = 'planted ' + relative + '\n') {
	const file = path.join(repository, relative);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, content);
}

/**
 * Plants a committed checkout and answers the original inventory for it.
 * @param {string} root Temporary folder that receives the checkout.
 * @param {object} [extra] More committed files, path to content.
 * @returns {object} `repository`, `epoch` and the mutable `inventory` answer.
 */
function plantedRepository(root, extra = {}) {
	const repository = fs.mkdtempSync(path.join(root, 'checkout-'));
	for (const relative of [...evidence.INPUTS, ...evidence.LOADERS]) put(repository, relative);
	for (const [relative, content] of Object.entries({ [ORIGINAL]: 'one\n', ...extra }))
		put(repository, relative, content);
	run(repository, 'init', '-q');
	run(repository, 'config', 'user.name', 'Planted');
	run(repository, 'config', 'user.email', 'planted@example.invalid');
	run(repository, 'config', 'maintenance.auto', 'false');
	run(repository, 'add', '--all', '--force');
	run(repository, 'commit', '-qm', 'Planted clock sources');
	const epoch = {
		candidate: run(repository, 'rev-parse', 'HEAD'),
		run_id: '123',
		run_attempt: '2',
		architecture: 'arm64'
	};
	const inventory = { sources: { [ORIGINAL]: sha(Buffer.from('one\n')) } };
	base.sourceReceipt = () => structuredClone(inventory);
	return { repository, epoch, inventory };
}

module.exports = { ORIGINAL, base, evidence, git, plantedRepository, put, run };
