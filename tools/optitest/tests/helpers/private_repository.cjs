// tests/helpers/private_repository.cjs

/** A throwaway Git repository for one test, on a branch named dev. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnvironment } = require('../../src/git_environment.cjs');
const { temporaryFolder } = require('./temporary_folder.cjs');

const AUTHOR = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];

/**
 * Makes a repository that goes with its test.
 * @param {{after: Function}} t The test.
 * @returns {{root: string, git: (...args: string[]) => string, write: (files: Record<string, string>) => void, commit: (files: Record<string, string>, message?: string) => string}}
 */
function privateRepository(t) {
	const root = temporaryFolder(t, 'repository');
	const git = (...args) => {
		const done = spawnSync('git', [...AUTHOR, ...args], {
			cwd: root,
			env: isolatedGitEnvironment(),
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

/**
 * Makes a repository with a base commit, one change after it, and dependencies no
 * commit holds.
 * @param {{after: Function}} t The test.
 * @param {string} ignored Folder the worktrees go in.
 * @returns {{repo: ReturnType<typeof privateRepository>, base: string}}
 */
function changedRepository(t, ignored) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'base', '.gitignore': `node_modules\n${ignored}\n` });
	repo.commit({ 'a.txt': 'change' });
	repo.write({ 'node_modules/shared/index.js': 'x' });
	return { repo, base };
}

module.exports = { changedRepository, privateRepository };
