// tools/test/lib/push-base.cjs

/**
 * ==============================================================================
 * MODULE: Base of a Pushed Range
 * DESCRIPTION:
 * Finds the pushed commit a working branch differs from the least, so the
 * pre-push hook checks what the branch adds and not what it was built on.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-29 a branch of 18 files, started from an integration branch, was
 * measured from dev: 1,059 files, every suite, more than an hour for a tree that
 * had passed the same hook minutes earlier under the other branch's name.
 *
 * FEATURES & RATIONALE:
 * 1. The two trees are compared whole, so the files that differ from a verified
 *    tree are all that can change its verdict, through a merge as well.
 * 2. Only a commit that was the tip of a remote branch counts: the hook of that
 *    push checked that very tree. A commit in the middle of a push was never
 *    checked alone, and one GitHub made itself passed no hook.
 * 3. This checkout knows a tip from the remote's branches and from what its
 *    reflogs say they named. A tip it never saw is a longer check, no more.
 * 4. The base the hook would take otherwise stays a candidate, so a range never
 *    grows. Pushes to dev and main do not come here.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { mergeBases } = require('../../lib/host/merge-bases.cjs');

const TRUNK = 'dev';
const REMOTE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;
// What GitHub signs a commit with that it made itself: a merge or an edit in
// the browser, a dependency update.
const GITHUB_COMMITTER = 'noreply@github.com';
const GIT_OUTPUT_MOST = 1 << 28;

/** Runs git and returns its output lines. */
function lines(cwd, args, input) {
	return execFileSync('git', args, {
		cwd,
		encoding: 'utf8',
		input,
		maxBuffer: GIT_OUTPUT_MOST,
		stdio: [input === undefined ? 'ignore' : 'pipe', 'pipe', 'pipe']
	})
		.split('\n')
		.filter(Boolean);
}

/** Every commit the reflogs of a folder say a ref named, before or after a move. */
function loggedTips(folder) {
	if (!fs.existsSync(folder)) return [];
	return fs
		.readdirSync(folder, { withFileTypes: true, recursive: true })
		.filter((entry) => entry.isFile())
		.flatMap((entry) =>
			fs
				.readFileSync(path.join(entry.parentPath, entry.name), 'utf8')
				.split('\n')
				.flatMap((line) => line.split(' ', 2))
		);
}

/** The commits this checkout saw at the tip of a branch of the remote. */
function seenTips(cwd, remote) {
	const refs = `refs/remotes/${remote}`;
	const [logs] = lines(cwd, ['rev-parse', '--path-format=absolute', '--git-path', `logs/${refs}`]);
	return new Set([
		...lines(cwd, ['for-each-ref', '--format=%(objectname)', refs]),
		...loggedTips(logs)
	]);
}

/** Whether a pushed range holds a commit of its own, not merges alone. */
const hasPatch = (cwd, base, head) =>
	lines(cwd, ['rev-list', '--no-merges', '--max-count=1', `${base}..${head}`]).length > 0;

/**
 * The base a push to a working branch is measured from.
 * @param {string} cwd Checkout root.
 * @param {string} remote Name of the remote, or its address when it has none.
 * @param {string} head Pushed commit.
 * @param {string} fallback The branch's own tip on the remote, or where it left dev.
 * @returns {{base: string, files: number, fallbackFiles: number}} The pushed commit
 *   head differs from in the fewest files; head itself when it was pushed already.
 */
function pushBase(cwd, remote, head, fallback) {
	const filesFrom = (base) =>
		lines(cwd, ['diff', '--name-only', '--no-renames', base, head]).length;
	const fallbackFiles = filesFrom(fallback);
	let best = { base: fallback, files: fallbackFiles, fallbackFiles };
	const trunk = `refs/remotes/${remote}/${TRUNK}`;
	// A push to a bare address has no remote branches to compare with, and a
	// checkout of one branch does not have where it left dev.
	if (!REMOTE_NAME.test(remote) || lines(cwd, ['for-each-ref', trunk]).length === 0) return best;
	const tips = seenTips(cwd, remote);
	const added = lines(cwd, ['log', '--format=%H %ce', head, '--not', trunk])
		.map((line) => line.split(' '))
		.filter(([commit, committer]) => tips.has(commit) && committer !== GITHUB_COMMITTER)
		.map(([commit]) => commit);
	if (added.includes(head)) return { base: head, files: 0, fallbackFiles };
	const left = mergeBases((args) => lines(cwd, args).join('\n'), trunk, head);
	const candidates = left.concat(added);
	// A tip another candidate holds is further away.
	for (const base of lines(cwd, ['merge-base', '--independent', ...candidates])) {
		const files = filesFrom(base);
		if (files < best.files && hasPatch(cwd, base, head)) best = { base, files, fallbackFiles };
	}
	return best;
}

module.exports = { pushBase };
