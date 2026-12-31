// tools/test/test-push-base.cjs

/**
 * ==============================================================================
 * MODULE: Base of a Pushed Range Tests
 * DESCRIPTION:
 * Proves in a private repository which pushed commit a working branch is measured
 * from: the tip it was started from or merged, never a commit no hook checked,
 * and what the hook took before when nothing nearer is known.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { pushBase } = require('./lib/push-base.cjs');
const { mergeBases, nearestMergeBase } = require('../lib/host/merge-bases.cjs');

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-push-base-'));
const COMMITTER = 'fixture@example.invalid';
let checks = 0;

/** Runs git in the private repository, as a given committer. */
function git(args, committer = COMMITTER) {
	const identity = ['-c', 'user.name=Fixture', '-c', `user.email=${committer}`];
	const result = spawnSync('git', [...identity, ...args], { cwd: work, encoding: 'utf8' });
	assert.equal(result.status, 0, `git ${args.join(' ')} failed: ${result.stderr}`);
	return result.stdout.trim();
}

/** Commits new files, each named after the commit. */
function commit(name, count = 1, committer = COMMITTER) {
	for (let index = 0; index < count; index += 1)
		fs.writeFileSync(path.join(work, `${name}-${index}.txt`), name);
	git(['add', '.']);
	git(['commit', '-q', '-m', name], committer);
	return git(['rev-parse', 'HEAD']);
}

/** What a push or a fetch leaves behind: the remote branch and its reflog. */
const pushed = (branch, sha) =>
	git(['update-ref', '--create-reflog', '-m', 'push', `refs/remotes/origin/${branch}`, sha]);

/** Checks the base of a push, and that the range never grows. */
function expectBase(head, fallback, base, why, remote = 'origin') {
	const found = pushBase(work, remote, head, fallback);
	assert.equal(found.base, base, why);
	assert.ok(found.files <= found.fallbackFiles, why);
	checks += 1;
	return found;
}

try {
	git(['init', '-q', '-b', 'dev']);
	const dev = commit('dev');
	pushed('dev', dev);
	git(['switch', '-q', '-c', 'batch']);
	const middle = commit('middle', 2);
	const batch = commit('batch', 8);
	pushed('batch', batch);

	// A branch started from an integration branch: what it adds, not the batch.
	git(['switch', '-q', '-c', 'child']);
	const child = commit('child', 3);
	const first = expectBase(child, dev, batch, 'the tip the branch was started from');
	assert.deepEqual([first.files, first.fallbackFiles], [3, 13]);

	// The integration branch goes on: its earlier tip was checked all the same.
	git(['switch', '-q', 'batch']);
	const later = commit('later', 5);
	pushed('batch', later);
	expectBase(child, dev, batch, 'an earlier tip the reflog names');

	// The branch takes the batch in: the tip it differs from the least wins over
	// its own, and what it adds is still in the range.
	pushed('child', child);
	git(['switch', '-q', 'child']);
	git(['merge', '-q', '--no-edit', 'batch']);
	const merged = git(['rev-parse', 'HEAD']);
	assert.equal(expectBase(merged, child, later, 'the merged tip').files, 3);

	// A later commit of the branch is measured from its own tip.
	pushed('child', merged);
	const next = commit('next');
	expectBase(next, merged, merged, 'the own tip when nothing is nearer');

	// The same commit under another name was checked already.
	pushed('child', next);
	expectBase(next, dev, next, 'a commit pushed already');

	// A commit in the middle of a push was never checked alone.
	git(['switch', '-q', '-c', 'from-the-middle', middle]);
	const fromMiddle = commit('fork');
	expectBase(fromMiddle, dev, dev, 'an unchecked commit is no base');

	// GitHub's own commits passed no hook.
	git(['switch', '-q', '-c', 'made-on-github', dev]);
	const made = commit('browser', 4, 'noreply@github.com');
	pushed('made-on-github', made);
	expectBase(commit('after'), dev, dev, 'a commit GitHub made is no base');

	// A merge alone has no patch to identify the push by.
	git(['switch', '-q', '-c', 'merge-only', dev]);
	git(['merge', '-q', '--no-ff', '--no-edit', batch]);
	fs.writeFileSync(path.join(work, 'by-hand.txt'), 'resolved');
	git(['add', '.']);
	git(['commit', '-q', '--amend', '--no-edit']);
	expectBase(git(['rev-parse', 'HEAD']), dev, dev, 'a range of merges keeps the longer check');

	// Two branches that took each other in left dev twice: the closest place counts, whichever
	// of the two Git prints first.
	for (const [near, far] of [
		['one', 'two'],
		['three', 'four']
	]) {
		git(['switch', '-q', '-c', near, dev]);
		const close = near === 'one' ? commit(near, 9) : commit(near, 1);
		git(['switch', '-q', '-c', far, dev]);
		const away = near === 'one' ? commit(far, 1) : commit(far, 9);
		git(['merge', '-q', '--no-edit', close]);
		pushed('dev', git(['rev-parse', 'HEAD']));
		git(['switch', '-q', near]);
		git(['merge', '-q', '--no-edit', away]);
		const twice = commit(`after-${near}`, 2);
		const run = (args) => git(args);
		assert.deepEqual(
			mergeBases(run, 'refs/remotes/origin/dev', twice).sort(),
			[close, away].sort()
		);
		const nearest = near === 'one' ? close : away;
		assert.equal(nearestMergeBase(run, 'refs/remotes/origin/dev', twice), nearest);
		expectBase(twice, dev, nearest, 'the closest of two merge bases');
	}
	pushed('dev', dev);
	assert.equal(
		nearestMergeBase((args) => git(args), dev, child),
		dev,
		'the only one'
	);

	// A push to a bare address names no remote branches.
	expectBase(child, dev, dev, 'no remote name', 'https://example.invalid/r.git');
	expectBase(child, dev, dev, 'a remote whose dev was never fetched', 'elsewhere');
	assert.throws(() => pushBase(work, 'origin', 'missing', dev), 'an unknown commit is an error');
} finally {
	fs.rmSync(work, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}

console.log(`[OK] push base: ${checks} choices of a pushed commit passed.`);
