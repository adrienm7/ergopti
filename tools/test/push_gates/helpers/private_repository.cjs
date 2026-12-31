// tools/test/push_gates/helpers/private_repository.cjs

/** A throwaway Git repository for one test, on a branch named dev. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');

const AUTHOR = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];

/**
 * Makes a repository that goes with its test.
 * @param {{after: Function}} t The test.
 * @returns {{root: string, git: (...args: string[]) => string, write: (files: Record<string, string>) => void, commit: (files: Record<string, string>, message?: string) => string}}
 */
function privateRepository(t) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-repo-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }));
	const git = (...args) => {
		const done = spawnSync('git', [...AUTHOR, ...args], {
			cwd: root,
			env: isolatedGitEnv(),
			encoding: 'utf8'
		});
		assert.equal(done.status, 0, `git ${args.join(' ')}: ${done.stderr}`);
		return done.stdout.trim();
	};
	const write = (files) => {
		for (const [name, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
			fs.writeFileSync(path.join(root, name), text);
		}
	};
	const commit = (files, message = 'change') => {
		write(files);
		git('add', '--all');
		git('commit', '--quiet', '--allow-empty', '-m', message);
		return git('rev-parse', 'HEAD');
	};
	git('init', '--quiet', '-b', 'dev');
	git('config', 'core.autocrlf', 'false');
	return { root, git, write, commit };
}

module.exports = { privateRepository };
