// tools/test/mutation/tools/maintainer-moves/join_dev.test.js

/**
 * ==============================================================================
 * MODULE: Late Branch Over The Renames Test
 * DESCRIPTION:
 * Runs join_dev.sh on a planted repository whose dev was renamed by two tools: a late
 * branch keeps its work under the new names, a true conflict stops it once, and a
 * commit it would lose is refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { bashExecutable } from '../../../../lib/host/git-bash.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { isolatedGitEnv } from '../../../lib/isolated-git-env.cjs';

const SCRIPT = repoPaths.abs('tools.maintainer', 'renames', 'join_dev.sh');

/** A renaming tool that gives one letter of the file names another, as the real ones do. */
const tool = (from, to) => `set -e
moved=
for file in $(git ls-files); do
	now="$(echo "$file" | tr '${from}' '${to}')"
	case "$file" in tools/*) continue ;; esac
	if [ "$file" != "$now" ]; then git mv "$file" "$now"; moved=1; fi
done
if [ -n "$moved" ]; then git commit -q -m renamed -m "\${RENAME_LINE:-Rename-Step}: ${to}"; fi
`;

/** A repository whose branch `late` left dev before its renames. */
function plant(t, { among = false } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'join_dev_'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const env = {
		...isolatedGitEnv(),
		...Object.fromEntries(
			['AUTHOR', 'COMMITTER'].flatMap((who) => [
				[`GIT_${who}_NAME`, 'Planted'],
				[`GIT_${who}_EMAIL`, 'planted@invalid']
			])
		)
	};
	const run = (program, args) =>
		spawnSync(program, args, { cwd: root, encoding: 'utf8', env, timeout: 60_000 });
	const git = (...args) => {
		const done = run('git', args);
		assert.equal(done.status, 0, `git ${args.join(' ')}: ${done.stderr}`);
		return done.stdout.trim();
	};
	const commit = (files, message) => {
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), text);
		}
		git('add', '--all');
		git('commit', '-q', '-m', message);
	};
	const rename = (file) => assert.equal(run(bashExecutable(), [file]).status, 0);
	git('init', '-q', '-b', 'dev');
	const [names, dashes] = ['tools/renames/app-names.sh', 'tools/underscores/underscores.sh'];
	commit({ 'package.json': '{"private":true}\n', 'a-one.txt': '1\n2\n3\n4\n5\n' }, 'start');
	git('branch', 'late');
	commit({ [names]: tool('z', 'y'), [dashes]: tool('-', '_'), 'z.txt': 'z\n' }, 'tools');
	rename(names);
	if (among) commit({ 'lost.txt': 'x\n' }, 'by hand');
	rename(dashes);
	commit({ 'after-all.txt': 'x\n' }, 'after');
	git('switch', '-q', 'late');
	return { root, git, commit, run, join: () => run(bashExecutable(), [SCRIPT, 'dev']) };
}

test('a late branch keeps its work under the new names, whatever it changed', (t) => {
	const repo = plant(t);
	repo.commit({ 'a-one.txt': '1\n2\n3\n4\nfive\n', 'b-two.txt': 'mine\n' }, 'work');
	const done = repo.join();
	assert.equal(done.status, 0, done.stderr);
	assert.match(done.stdout, /^\[join\] done: 2 file\(s\) differ from dev$/m);
	assert.deepEqual(repo.git('diff', '--name-status', 'dev', 'HEAD').split('\n'), [
		'M\ta_one.txt',
		'A\tb_two.txt'
	]);
	repo.git('merge-base', '--is-ancestor', 'dev', 'HEAD');
	assert.equal(repo.git('log', '--first-parent', '--format=%H', '--grep=^Rename-Step: '), '');
	const again = repo.join();
	assert.equal(again.status, 0, again.stderr);
	assert.doesNotMatch(again.stdout, /1\/4/, 'a second run only merges what is new');
});

test('a true conflict stops it, and the same command goes on once it is resolved', (t) => {
	const repo = plant(t);
	repo.commit({ 'z.txt': 'mine\n' }, 'the same file');
	const stopped = repo.join();
	assert.equal(stopped.status, 1);
	assert.match(stopped.stderr, /resolve the conflicts, commit, and run this again/);
	assert.match(repo.join().stderr, /commit or discard the changes/);
	repo.commit({ 'z.txt': 'both\n' }, 'resolved');
	const done = repo.join();
	assert.equal(done.status, 0, done.stderr);
	assert.equal(repo.git('show', 'HEAD:y.txt'), 'both');
});

test('a commit made by hand among the renames is refused, for its change would be lost', (t) => {
	const refused = plant(t, { among: true }).join();
	assert.equal(refused.status, 1);
	assert.match(refused.stderr, /would be lost: [0-9a-f]+ by hand/);
});

test('a dev without the renames, or a branch with a part of them, is merged as usual', (t) => {
	const repo = plant(t);
	assert.match(repo.run(bashExecutable(), [SCRIPT, 'late']).stderr, /late holds no rename/);
	const first = repo.git('log', '--reverse', '--format=%H', '--grep=^Rename-Step: ', 'dev');
	repo.git('merge', '-q', '--no-edit', first.split('\n')[0]);
	assert.match(repo.join().stderr, /holds a part of the renames/);
});
