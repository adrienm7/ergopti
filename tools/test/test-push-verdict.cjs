// tools/test/test-push-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Reusable Pre-Push Verdict Tests
 * DESCRIPTION:
 * Proves in private repositories that a passing verdict is reused for the same
 * patches rebased onto upstream commits that touch none of their files, that
 * upstream changes to the patch's files re-run only their gates, and that any
 * other change of patch or base re-runs everything.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const Verdict = require('./push-verdict.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-push-verdict-'));
let checks = 0;

/** Runs git in the private repository. */
function git(...args) {
	const result = spawnSync(
		'git',
		['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', ...args],
		{ cwd: work, encoding: 'utf8' }
	);
	assert.equal(result.status, 0, `git ${args.join(' ')} failed: ${result.stderr}`);
	return result.stdout.trim();
}

/** Writes a file and commits it. */
function commit(file, text, message) {
	fs.writeFileSync(path.join(work, file), text);
	git('add', file);
	git('commit', '-q', '-m', message);
	return git('rev-parse', 'HEAD');
}

/** A selector stub: the plan's gates for a range, or the gates of given files. */
function selector(planned, byFile = {}) {
	const calls = [];
	const select = (range, files, textRange) => {
		calls.push({ range, files, textRange });
		return files === null ? planned : [...new Set(files.flatMap((file) => byFile[file] || []))];
	};
	select.calls = calls;
	return select;
}

try {
	git('init', '-q', '-b', 'dev');
	fs.writeFileSync(path.join(work, 'a.txt'), 'one\ntwo\nthree\nfour\nfive\nsix\n');
	fs.writeFileSync(path.join(work, 'b.txt'), 'b\n');
	git('add', '.');
	git('commit', '-q', '-m', 'base');
	const base = git('rev-parse', 'HEAD');
	git('switch', '-q', '-c', 'work');
	const head = commit('a.txt', 'ONE\ntwo\nthree\nfour\nfive\nsix\n', 'patch');

	// No verdict yet: everything runs.
	assert.equal(Verdict.plan(work, base, head, selector(['js'])).decision, 'full');
	checks++;
	const recorded = Verdict.record(work, base, head, ['js', 'format']);
	assert.deepEqual(recorded.files, ['a.txt']);
	assert.deepEqual(recorded.gates, ['format', 'js']);
	// The same push again: reused, nothing runs.
	assert.equal(Verdict.plan(work, base, head, selector(['js', 'format'])).decision, 'reuse');
	checks++;

	// dev moves with a file the patch does not touch; the rebased patch keeps
	// its patch-id and reuses the verdict without running any gate.
	git('switch', '-q', 'dev');
	const unrelated = commit('b.txt', 'b2\n', 'upstream b');
	git('switch', '-q', 'work');
	git('rebase', '-q', unrelated);
	const rebased = git('rev-parse', 'HEAD');
	assert.notEqual(rebased, head);
	const reuse = Verdict.plan(
		work,
		unrelated,
		rebased,
		selector(['js', 'format'], { 'a.txt': ['js'] })
	);
	assert.equal(reuse.decision, 'reuse', reuse.reason);
	checks++;
	// A gate the current plan selects that the verdict lacks still runs.
	const grown = Verdict.plan(work, unrelated, rebased, selector(['js', 'format', 'ahk-suite']));
	assert.deepEqual([grown.decision, grown.gates], ['gates', ['ahk-suite']]);
	checks++;

	// dev moves and changes the patch's file elsewhere: the patch still applies
	// with the same patch-id, and only the gates that file selects re-run.
	git('switch', '-q', 'dev');
	const touching = commit('a.txt', 'one\ntwo\nthree\nfour\nfive\nSIX\n', 'upstream a');
	git('switch', '-q', 'work');
	git('rebase', '-q', touching);
	const rebasedAgain = git('rev-parse', 'HEAD');
	const select = selector(['js', 'format'], { 'a.txt': ['format'], 'b.txt': ['js'] });
	const partial = Verdict.plan(work, touching, rebasedAgain, select);
	assert.deepEqual([partial.decision, partial.gates], ['gates', ['format']], partial.reason);
	// The touched files' gates are read over the upstream range, not the patch.
	assert.deepEqual(select.calls[1].files, ['a.txt']);
	assert.equal(select.calls[1].textRange, base + '..' + touching);
	checks++;
	// The partial re-run's record keeps the earlier gates beside the new ones.
	assert.deepEqual(Verdict.record(work, touching, rebasedAgain, ['format']).gates, [
		'format',
		'js'
	]);
	assert.equal(
		Verdict.plan(work, touching, rebasedAgain, selector(['js', 'format'])).decision,
		'reuse'
	);
	checks++;

	// A changed patch, or a base that does not descend from the verified one,
	// runs everything.
	const amended = commit('a.txt', 'ONE\nTWO\nthree\nfour\nfive\nSIX\n', 'patch 2');
	assert.equal(Verdict.plan(work, touching, amended, selector(['js'])).decision, 'full');
	git('switch', '-q', '-c', 'side', base);
	const side = commit('c.txt', 'c\n', 'side base');
	git('cherry-pick', rebasedAgain);
	assert.equal(
		Verdict.plan(work, side, git('rev-parse', 'HEAD'), selector(['js'])).decision,
		'full'
	);
	checks++;

	// overlap names the patch files a moved remote changed, and refuses a rewrite.
	assert.deepEqual(Verdict.overlap(work, base, unrelated, base, head), []);
	assert.deepEqual(Verdict.overlap(work, base, touching, base, head), ['a.txt']);
	assert.throws(() => Verdict.overlap(work, touching, base, base, head));
	checks++;

	// An empty range has no patch to vouch for; a malformed store fails loudly.
	assert.throws(() => Verdict.plan(work, head, head, selector([])));
	fs.writeFileSync(Verdict.storePath(work), '{"schema_version":2}');
	assert.throws(() => Verdict.plan(work, base, head, selector([])));
	fs.rmSync(Verdict.storePath(work));
	checks++;

	// The store keeps the newest verdicts only.
	git('switch', '-q', 'work');
	for (let index = 0; index <= Verdict.MAX_VERDICTS; index += 1) {
		const sha = commit('b.txt', `bulk ${index}\n`, `bulk ${index}`);
		Verdict.record(work, git('rev-parse', 'HEAD~1'), sha, ['js']);
	}
	assert.equal(Verdict.readStore(work).verdicts.length, Verdict.MAX_VERDICTS);
	checks++;

	// A range whose patch is larger than one git call may give goes through a
	// file, with the same identity: one commit of 512 MB of word data stopped
	// every push of its branch with ENOBUFS (2026-12-28).
	const before = git('rev-parse', 'HEAD');
	const line = 'x'.repeat(60);
	const large = (tag) =>
		Array.from({ length: 50 }, (_, i) => `${tag} ${i} ${line}`).join('\n') + '\n';
	commit('c.txt', large('first'), 'large first');
	const after = commit('c.txt', large('second'), 'large second');
	const most = git('log', '-p', '-1', '--no-color', '--no-ext-diff', after).length / 2;
	assert.ok(git('log', '-p', '--no-color', '--no-ext-diff', `${before}..${after}`).length > most);
	assert.deepEqual(
		Verdict.patchIdentity(work, before, after, most),
		Verdict.patchIdentity(work, before, after)
	);
	checks++;
} finally {
	fs.rmSync(work, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}

// verify-change honours --only-gates: a gate the change does not select is
// refused, a selected one is kept alone. The planned change is a commit built
// here on top of HEAD (this file with one more line), through a private index
// and commit-tree, so the range exists in a one-commit CI checkout and the
// working tree is left alone.
{
	const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
	const index = path.join(os.tmpdir(), `push-verdict-index-${process.pid}`);
	const rootGit = (args, options = {}) =>
		execFileSync('git', args, {
			cwd: ROOT,
			encoding: 'utf8',
			env: {
				...process.env,
				GIT_INDEX_FILE: index,
				GIT_AUTHOR_NAME: 'Push verdict fixture',
				GIT_AUTHOR_EMAIL: 'fixture@invalid',
				GIT_COMMITTER_NAME: 'Push verdict fixture',
				GIT_COMMITTER_EMAIL: 'fixture@invalid'
			},
			...options
		}).trim();
	let fixture;
	try {
		rootGit(['read-tree', 'HEAD']);
		const blob = rootGit(['hash-object', '-w', '--stdin'], {
			input: fs.readFileSync(__filename, 'utf8') + '\n'
		});
		const self = path.relative(ROOT, __filename).split(path.sep).join('/');
		rootGit(['update-index', '--cacheinfo', `100644,${blob},${self}`]);
		fixture = rootGit(['commit-tree', rootGit(['write-tree']), '-p', 'HEAD', '-m', 'fixture']);
	} finally {
		fs.rmSync(index, { force: true });
	}
	const range = `--range=HEAD..${fixture}`;
	const plan = (gates) =>
		spawnSync(
			process.execPath,
			[`${repoPaths.rel('tools.test')}/verify-change.cjs`, '--plan', range, gates],
			{
				cwd: ROOT,
				encoding: 'utf8'
			}
		);
	const refused = plan('--only-gates=nope');
	assert.equal(refused.status, 2, refused.stdout + refused.stderr);
	assert.match(refused.stderr, /does not select: nope/);
	const kept = plan('--only-gates=format');
	assert.equal(kept.status, 0, kept.stdout + kept.stderr);
	assert.match(kept.stdout, /running only format/);
	assert.match(kept.stdout, /^ {3}- format/m);
	assert.doesNotMatch(kept.stdout, /^ {3}- js/m);
	checks++;
}

console.log(`[OK] push verdict: ${checks} reuse, partial re-run and refusal checks passed.`);
