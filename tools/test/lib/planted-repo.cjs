// tools/test/lib/planted-repo.cjs

/**
 * ==============================================================================
 * MODULE: Planted Git Repository
 * DESCRIPTION:
 * The three operations a test needs on a repository it plants in a temporary
 * folder, isolated from the repository a hook runs in.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');

/**
 * @param {string} root The folder of the repository.
 * @returns {{git: (...args: string[]) => string, write: (file: string, content: string|Buffer) => void,
 *   commit: (message: string) => string}} git runs a command; write plants a file;
 *   commit commits everything and answers the commit.
 */
function plantedRepo(root) {
	const git = (...args) =>
		execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@invalid', ...args], {
			cwd: root,
			encoding: 'utf8',
			env: isolatedGitEnv()
		}).trim();
	const write = (file, content) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), content);
	};
	const commit = (message) => {
		git('add', '-A');
		git('commit', '-q', '--no-gpg-sign', '--allow-empty', '-m', message);
		return git('rev-parse', 'HEAD');
	};
	return { git, write, commit };
}

module.exports = { plantedRepo };
