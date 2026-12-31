// tools/test/mutation/tools/ci/finished-branches-command.test.js

/**
 * ==============================================================================
 * MODULE: Finished Branches Command Tests
 * DESCRIPTION:
 * Runs finished-branches.cjs ({tools.ci}/runner) on a real remote with a scripted
 * GitHub: which branches it removes, which it only names, and the commit a push
 * that arrives meanwhile leaves in place.
 *
 * ROOT CAUSE ENCODED:
 * The decision was proven, but the command that removes branches of the remote
 * was run by nothing. A wrong name or lease there deletes someone's work.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import isolatedGit from '../../../lib/isolated-git-env.cjs';
import { fakeProcess, load, tool } from '../lib/load-source.js';

isolatedGit.isolateProcessGitEnv();

const HOUR_MS = 60 * 60 * 1000;
const AUTHOR = ['-c', 'user.name=Test', '-c', 'user.email=test@example.org'];
const SCRIPT = tool('ci', 'runner', 'finished-branches.cjs');
const REPOSITORY = 'someone/project';

const git = (cwd, ...args) =>
	childProcess
		.execFileSync('git', [...AUTHOR, ...args], { cwd, encoding: 'utf8', stdio: 'pipe' })
		.trim();

/** A remote where each branch but « ahead » is held by dev, and its clone. */
function remote(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'finished-branches-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const [origin, clone] = ['origin.git', 'clone'].map((name) => path.join(root, name));
	git(root, 'init', '-q', '--bare', '-b', 'dev', origin);
	git(root, 'clone', '-q', origin, clone);
	git(clone, 'checkout', '-q', '-b', 'dev');
	const commit = (name) => {
		fs.writeFileSync(path.join(clone, name), name);
		git(clone, 'add', name);
		git(clone, 'commit', '-q', '-m', name);
	};
	commit('start');
	for (const name of ['main', 'done', 'fresh', 'used', 'silent']) git(clone, 'branch', name);
	git(clone, 'checkout', '-q', '-b', 'ahead');
	commit('work');
	git(clone, 'checkout', '-q', 'dev');
	commit('later');
	git(clone, 'push', '-q', 'origin', '--all');
	git(clone, 'fetch', '-q', 'origin');
	git(clone, 'remote', 'set-head', 'origin', 'dev');
	return { origin, clone };
}

/** Runs the command; `during` acts on the remote between its judgment and a removal. */
function run({
	clone,
	args,
	env = { GITHUB_REPOSITORY: REPOSITORY },
	gh = {},
	git: gitAnswer = null,
	during = () => {}
}) {
	const asked = [];
	const pushes = { done: 48, fresh: 1, used: 48 };
	const answer = (address) => {
		asked.push(address);
		const [, name] = /activity\?ref=refs%2Fheads%2F(\w+)&per_page=1$/.exec(address) || [];
		if (name)
			return name in pushes
				? [{ timestamp: new Date(Date.now() - pushes[name] * HOUR_MS).toISOString() }]
				: [];
		const page = Number(/&page=(\d+)$/.exec(address)[1]);
		// A first page that is full: the branch in use is on the second one.
		const other = { head: { ref: 'fork' }, base: { ref: 'dev' } };
		return page === 1 ? Array(100).fill(other) : [{ head: { ref: 'used' }, base: { ref: 'dev' } }];
	};
	const spawnSync = (program, argv, options) => {
		if (program === 'gh') {
			assert.equal(argv[0], 'api');
			return { status: 0, stdout: JSON.stringify(answer(argv[1])), stderr: '', ...gh };
		}
		if (gitAnswer) return { status: null, stdout: null, stderr: null, ...gitAnswer };
		if (argv[0] === 'push') during();
		return childProcess.spawnSync(program, argv, options);
	};
	const loaded = load(SCRIPT, {
		main: true,
		process: fakeProcess({ argv: ['node', SCRIPT, ...args], env }),
		fakes: { child_process: { spawnSync }, '../../lib/repo-paths.cjs': { REPO_ROOT: clone } }
	});
	return { asked, rows: loaded.console.out.map((line) => line.split('\t')) };
}
const branches = (folder) =>
	git(folder, 'for-each-ref', '--format=%(refname:short)', 'refs/heads').split('\n');

test('only a held, quiet and unused branch goes, and each other one says why', (t) => {
	const { origin, clone } = remote(t);
	const tip = (name) => git(origin, 'rev-parse', name);
	const held = 'every commit is on dev';
	const expected = [
		['keep', 'ahead', tip('ahead'), 'holds work dev does not have', '1 files, first work'],
		['keep', 'dev', tip('dev'), 'lasting branch', ''],
		['remove', 'done', tip('done'), held, ''],
		['keep', 'fresh', tip('fresh'), 'pushed less than a day ago', ''],
		['keep', 'main', tip('main'), 'lasting branch', ''],
		['keep', 'silent', tip('silent'), 'last push unknown', ''],
		['keep', 'used', tip('used'), 'open pull request', '']
	];
	const listed = run({ clone, args: ['list'] });
	assert.deepEqual(listed.rows, expected);
	assert.equal(branches(origin).length, 7, 'a list removes nothing');
	const pulls = (page) => `repos/${REPOSITORY}/pulls?state=open&per_page=100&page=${page}`;
	assert.deepEqual(listed.asked.slice(0, 2), [pulls(1), pulls(2)]);
	assert.ok(
		!listed.asked.some((address) => /heads%2F(ahead|main|dev)&/.test(address)),
		'nothing is asked of a branch that stays anyway'
	);
	assert.deepEqual(run({ clone, args: ['remove'] }).rows, expected);
	assert.deepEqual(branches(origin), ['ahead', 'dev', 'fresh', 'main', 'silent', 'used']);
});

test('a push that arrives meanwhile keeps the branch', (t) => {
	const { origin, clone } = remote(t);
	const moved = git(origin, 'rev-parse', 'ahead');
	const during = () => git(origin, 'update-ref', 'refs/heads/done', moved);
	assert.throws(() => run({ clone, args: ['remove'], during }), /^Error: git push: /);
	assert.equal(git(origin, 'rev-parse', 'done'), moved);
});

test('a command that is not whole, or a GitHub that fails, touches nothing', (t) => {
	const { origin, clone } = remote(t);
	for (const args of [[], ['delete']])
		assert.throws(() => run({ clone, args }), /^Error: usage: list \| remove$/);
	for (const env of [{}, ...['', 'project', 'a/b/c'].map((name) => ({ GITHUB_REPOSITORY: name }))])
		assert.throws(() => run({ clone, args: ['remove'], env }), /GITHUB_REPOSITORY is not set/);
	const lost = { error: new Error('no git here') };
	assert.throws(() => run({ clone, args: ['remove'], git: lost }), /^Error: no git here$/);
	const refused = { status: 1, stderr: 'HTTP 403\n' };
	assert.throws(() => run({ clone, args: ['remove'], gh: refused }), /gh api repos.*: HTTP 403$/);
	const absent = { error: new Error('no gh here') };
	assert.throws(() => run({ clone, args: ['remove'], gh: absent }), /no gh here/);
	assert.equal(branches(origin).length, 7);
});
