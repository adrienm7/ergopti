// tools/test/lib/scratch-repository.cjs

/**
 * ==============================================================================
 * MODULE: Scratch Repository
 * DESCRIPTION:
 * A throwaway Git repository for a test that plants files, commits and
 * compares revisions. It lives in the system temporary folder, never inside
 * the checkout, and is removed when the test's body returns or throws.
 *
 * FEATURES & RATIONALE:
 * 1. Its own identity: the commits need no user configuration.
 * 2. Isolated: the caller's GIT_DIR (a commit hook sets one) never points the
 *    scratch commands at the real repository.
 * 3. A body may be asynchronous: the folder then stays until its promise settles.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

require('./isolated-git-env.cjs').isolateProcessGitEnv();

const IDENTITY = Object.freeze(['-c', 'user.name=t', '-c', 'user.email=t@example.invalid']);

/**
 * Runs a body in a fresh repository, then removes it.
 * @param {(repo: {root: string, write: (rel: string, text: string) => void,
 *   read: (rel: string) => string, has: (rel: string) => boolean,
 *   remove: (rel: string) => void, git: (...args: string[]) => string,
 *   commit: (message: string) => string}) => void} body The test, given the
 * repository's root and helpers; commit() stages everything and returns the id.
 * @returns {void|Promise<void>} The body's promise, when it returns one.
 */
function withScratchRepository(body) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'scratch-repository-'));
	const at = (rel) => path.join(root, rel);
	const git = (...args) => {
		const run = spawnSync('git', [...IDENTITY, ...args], { cwd: root, encoding: 'utf8' });
		assert.equal(run.status, 0, `git ${args[0]}: ${run.stderr}`);
		return run.stdout.trim();
	};
	const clean = () => fs.rmSync(root, { recursive: true, force: true });
	let pending;
	try {
		git('init', '-q');
		pending = body({
			root,
			git,
			write(rel, text) {
				fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
				fs.writeFileSync(at(rel), text);
			},
			read: (rel) => fs.readFileSync(at(rel), 'utf8'),
			has: (rel) => fs.existsSync(at(rel)),
			remove: (rel) => fs.rmSync(at(rel)),
			commit(message) {
				git('add', '-A');
				git('commit', '-q', '-m', message);
				return git('rev-parse', 'HEAD');
			}
		});
	} finally {
		if (!pending?.then) clean();
	}
	return pending?.then ? pending.finally(clean) : undefined;
}

module.exports = { withScratchRepository };
