// src/base_checkout.cjs

/**
 * ==============================================================================
 * MODULE: The Base Of A Change, Checked Out
 * DESCRIPTION:
 * A temporary detached worktree of the base commit, where a red is run again to know
 * whether the change made it.
 *
 * FEATURES & RATIONALE:
 * 1. The links to the shared dependencies go before the worktree, so that removing it
 *    cannot follow them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnvironment } = require('./git_environment.cjs');
const { temporaryPrefix } = require('./identity.cjs');

/**
 * Checks the base of a change out into a temporary detached worktree that
 * shares the checkout's dependencies.
 * @param {string} repoRoot The checkout under test.
 * @param {string} baseRef The base commit.
 * @param {{folder: string, shared: string[]}} places The ignored folder of the main
 *   checkout that holds temporary worktrees, and the folders at the root to link.
 * @returns {{root: string, dispose: () => void}} The worktree and its remover.
 */
function createBaseWorktree(repoRoot, baseRef, { folder, shared }) {
	const env = isolatedGitEnvironment();
	const git = (args, cwd = repoRoot) => {
		const result = spawnSync('git', args, {
			maxBuffer: 64 * 1024 * 1024,
			cwd,
			env,
			encoding: 'utf8',
			windowsHide: true
		});
		if (result.error || result.status !== 0)
			throw new Error(`git ${args.join(' ')} failed: ${result.error?.message || result.stderr}`);
		return result.stdout;
	};
	// Beside the checkouts, on the repository's own drive, in the ignored
	// worktree folder: the system temporary drive may lack room for a checkout.
	const common = git(['rev-parse', '--path-format=absolute', '--git-common-dir']).trim();
	const parent = path.join(path.dirname(common), folder);
	fs.mkdirSync(parent, { recursive: true });
	const root = fs.mkdtempSync(path.join(parent, temporaryPrefix('base')));
	try {
		git(['worktree', 'add', '--detach', '--quiet', root, baseRef]);
	} catch (error) {
		fs.rmSync(root, { recursive: true, force: true });
		throw error;
	}
	const links = shared
		.filter((name) => fs.existsSync(path.join(repoRoot, name)))
		.map((name) => {
			const link = path.join(root, name);
			const target = fs.realpathSync(path.join(repoRoot, name));
			fs.symlinkSync(target, link, process.platform === 'win32' ? 'junction' : 'dir');
			return link;
		});
	const dispose = () => {
		for (const link of links.filter((name) => fs.existsSync(name))) {
			// rmdir removes the link alone; a recursive removal would follow it.
			if (process.platform === 'win32')
				spawnSync('cmd', ['/c', 'rmdir', link], { windowsHide: true });
			else fs.unlinkSync(link);
			if (fs.existsSync(link))
				throw new Error(`the base dependencies link ${link} could not be removed`);
		}
		git(['worktree', 'remove', '--force', root]);
	};
	return { root, dispose };
}

module.exports = { createBaseWorktree };
