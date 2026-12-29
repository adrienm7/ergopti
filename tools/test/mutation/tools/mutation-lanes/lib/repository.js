// tools/test/mutation/tools/mutation-lanes/lib/repository.js

/**
 * ==============================================================================
 * MODULE: Small Repositories for the Mutation Lane Tests
 * DESCRIPTION:
 * A temporary folder holding a repository of a few files, and the copy of it a
 * sandbox is made of.
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { isolatedGitEnv } from '../../../../lib/isolated-git-env.cjs';

/** Runs Git in a folder and returns what it wrote. */
export const git = (folder, ...args) =>
	execFileSync('git', args, {
		cwd: folder,
		env: isolatedGitEnv(),
		encoding: 'utf8',
		stdio: ['ignore', 'pipe', 'pipe']
	});

/** Writes files under a folder. */
export function write(folder, files) {
	for (const [file, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(folder, file)), { recursive: true });
		fs.writeFileSync(path.join(folder, file), text);
	}
}

/** Commits everything a folder holds. */
export function commit(folder, message = 'sample') {
	git(folder, 'add', '-A');
	git(folder, '-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-qm', message);
}

/** A temporary folder with a committed repository in `real`; `dispose` removes it. */
export function repository(files) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lane-')));
	const source = path.join(base, 'real');
	write(source, files);
	git(source, 'init', '-q');
	commit(source);
	return { base, source, dispose: () => fs.rmSync(base, { recursive: true, force: true }) };
}

/** Copies a working tree without its Git folder, times kept, as the lanes do. */
export function copyTree(source, to) {
	fs.cpSync(source, to, {
		recursive: true,
		preserveTimestamps: true,
		verbatimSymlinks: true,
		filter: (name) => path.basename(name) !== '.git'
	});
	return to;
}
