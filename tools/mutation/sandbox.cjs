// tools/mutation/sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Sandboxes
 * DESCRIPTION:
 * One copy of the checkout per worker, so mutants run side by side and the
 * working tree never holds one.
 *
 * FEATURES & RATIONALE:
 * 1. A copy holds the working tree's own state (tracked and new files), so a
 *    test written a minute ago counts before it is committed.
 * 2. A package source and its generated mounts hold the same bytes; a mutant is
 *    written to all of them, whichever one the tests load.
 * 3. A run has a folder of its own for its temporary files. Tests give theirs a
 *    fixed name, or one made from the time: in a shared folder two workers remove
 *    each other's, and that failure would count as a killed mutant.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

// The packages folder is linked into each copy, never copied.
const MODULES = 'node_modules';

/** Every file of a working tree Git tracks or would track, present on disk. */
function treeFiles(root = REPO_ROOT) {
	return gitPaths(root, ['ls-files', '-z', '--cached', '--others', '--exclude-standard']).filter(
		(file) => fs.existsSync(path.join(root, file))
	);
}

/** Gives the owner back every folder under one, itself included; links are not followed. */
function openFolders(folder) {
	const stat = fs.lstatSync(folder, { throwIfNoEntry: false });
	if (!stat?.isDirectory()) return;
	fs.chmodSync(folder, (stat.mode & 0o7777) | 0o700);
	for (const name of fs.readdirSync(folder)) openFolders(path.join(folder, name));
}

/** Removes a tree a mutant may have left folders in that nobody may open. */
function removeTree(folder, options = {}) {
	const remove = () => fs.rmSync(folder, { ...options, recursive: true, force: true });
	try {
		remove();
	} catch (error) {
		if (error.code !== 'EACCES' && error.code !== 'EPERM') throw error;
		openFolders(folder);
		remove();
	}
}

/** Removes a folder a child may still write in: that must not cost the report of a whole run. */
function removeOrTell(folder, what) {
	try {
		removeTree(folder, { maxRetries: 5, retryDelay: 1000 });
	} catch (error) {
		console.warn(`${what} stay in ${folder}: ${error.message}`);
	}
}

/** The variables that name the folder of the temporary files, on any system. */
const temporaryFolder = (folder) => ({ TMPDIR: folder, TMP: folder, TEMP: folder });

/**
 * Gives one run an empty folder for its temporary files, removed however it ends.
 * @param {string} base The folder it is made in, itself removed with the lane.
 * @param {(variables: Record<string, string>) => Promise<T>} work
 * @returns {Promise<T>}
 * @template T
 */
async function withTemporary(base, work) {
	const folder = fs.mkdtempSync(path.join(base, 'tmp-'));
	try {
		return await work(temporaryFolder(folder));
	} finally {
		removeOrTell(folder, 'The temporary files of a run');
	}
}

/** Copies the listed files of the working tree into a new folder. */
function copyTree(list, root) {
	fs.mkdirSync(root);
	const copy = spawnSync(
		bashExecutable(),
		[
			'-c',
			'set -o pipefail; tar -C "$1" --null -T "$2" -cf - | tar -C "$3" -xf -',
			'copy',
			REPO_ROOT,
			list,
			root
		],
		{ encoding: 'utf8' }
	);
	if (copy.status !== 0) throw new Error(`the sandbox copy failed: ${copy.stderr}`);
	const modules = path.join(REPO_ROOT, MODULES);
	if (fs.existsSync(modules)) fs.symlinkSync(modules, path.join(root, MODULES));
}

/**
 * Copies the working tree once per worker.
 * @param {number} count Workers.
 * @param {string[]} files Repository-relative paths.
 * @returns {{roots: string[], dispose: () => void}}
 */
function openSandboxes(count, files) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-'));
	const dispose = () => removeOrTell(base, 'The sandboxes');
	const roots = Array.from({ length: count }, (_, index) => path.join(base, `w${index}`));
	const list = path.join(base, 'files');
	try {
		// A checkout sharing its packages through a link lists that link as a file.
		fs.writeFileSync(list, files.filter((file) => file !== MODULES).join('\0'));
		for (const root of roots) copyTree(list, root);
	} catch (error) {
		dispose();
		throw error;
	}
	return { roots, dispose };
}

/**
 * The files holding the same bytes under the same name: a source and its mounts.
 * @param {string} file Repository-relative path.
 * @param {string[]} files Every file of the tree.
 * @param {string} [root] The tree.
 * @returns {string[]} The file itself first.
 */
function twins(file, files, root = REPO_ROOT) {
	const bytes = fs.readFileSync(path.join(root, file));
	const name = path.posix.basename(file);
	const same = files.filter(
		(other) =>
			other !== file &&
			path.posix.basename(other) === name &&
			bytes.equals(fs.readFileSync(path.join(root, other)))
	);
	return [file, ...same];
}

module.exports = {
	treeFiles,
	openSandboxes,
	openFolders,
	removeOrTell,
	removeTree,
	temporaryFolder,
	withTemporary,
	twins
};
