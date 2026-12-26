// tools/lib/drivers/driver-files.cjs

/**
 * ==============================================================================
 * MODULE: Files Of The Drivers
 * DESCRIPTION:
 * The one place where a check lists the files of a driver, its tests included:
 * from the disk (filesUnder) or from Git (trackedUnder).
 *
 * FEATURES & RATIONALE:
 * 1. A module keeps the unit tests of its drivers in its own folder
 *    (driver-tests.cjs). They are listed with the driver's tests folder, at their
 *    real path, so a check that scans a driver reads them. A trial that moved
 *    fourteen left 43 checks green while they had stopped reading them, because
 *    each walked the folders with its own code (2026-12-25).
 * 2. test-driver-files-single-list.cjs refuses a check that lists them itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../repo-paths.cjs');
const { gitPaths } = require('../host/git-paths.cjs');
const { testFolders, runnerPath } = require('./driver-tests.cjs');

/** Whether a repo-relative path is a folder or below it; '' is the repository. */
const isBelow = (file, folder) => folder === '' || file.startsWith(`${folder}/`);

/** The files below a folder, folders the caller skips left out. */
function walk(folder, skips, files = []) {
	for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
		const full = path.join(folder, entry.name);
		if (!entry.isDirectory()) files.push(full);
		else if (!skips(entry.name, full)) walk(full, skips, files);
	}
	return files;
}

/** The repo-relative POSIX path of a file. */
const relative = (file) => path.relative(REPO_ROOT, file).split(path.sep).join('/');

/**
 * Whether one of the folders a kept test would be in, below another, is skipped.
 * @param {string} named Its path in the driver's tests folder.
 * @param {string} folder The folder the listing starts from.
 * @param {(name: string, full: string) => boolean} skips Whether a folder is left out.
 * @returns {boolean}
 */
function isSkipped(named, folder, skips) {
	const parts = named.slice(folder.length + 1).split('/');
	return parts
		.slice(0, -1)
		.some((name, at) => skips(name, path.join(REPO_ROOT, folder, ...parts.slice(0, at + 1))));
}

/**
 * Every file below a folder, in the order the disk lists them, then the driver tests
 * that modules keep and that belong there. A symbolic link is a file, never a folder
 * to enter.
 * @param {string} directory Absolute folder; a missing one throws.
 * @param {(name: string, full: string) => boolean} [skips] Whether a folder is left out.
 * @returns {string[]} Absolute paths.
 */
function filesUnder(directory, skips = () => false) {
	const files = walk(directory, skips);
	const folder = relative(path.resolve(directory));
	if (folder.startsWith('..') || path.isAbsolute(folder)) return files;
	for (const kept of testFolders().flatMap((tests) => walk(path.join(REPO_ROOT, tests), skips))) {
		const named = runnerPath(relative(kept));
		if (
			!isBelow(relative(kept), folder) &&
			isBelow(named, folder) &&
			!isSkipped(named, folder, skips)
		)
			files.push(kept);
	}
	return files;
}

/**
 * The files Git knows below some folders, with the driver tests that modules keep and
 * that belong there.
 * @param {string[]} prefixes Repo-relative folders or files.
 * @param {{root?: string, untracked?: boolean}} [options] Another checkout, and whether
 *   the new files Git does not ignore count too.
 * @returns {string[]} Repo-relative POSIX paths.
 */
function trackedUnder(prefixes, { root = REPO_ROOT, untracked = false } = {}) {
	const kinds = untracked ? ['--cached', '--others', '--exclude-standard'] : ['--cached'];
	const list = (paths) => gitPaths(root, ['ls-files', '-z', ...kinds, '--', ...paths]);
	const folders = prefixes.map((prefix) => (prefix === '.' ? '' : prefix.replace(/\/$/, '')));
	const holds = (file) => folders.some((folder) => isBelow(file, folder));
	const kept = testFolders(root);
	return [
		...list(prefixes),
		...(kept.length ? list(kept).filter((file) => !holds(file) && holds(runnerPath(file))) : [])
	];
}

module.exports = Object.freeze({ filesUnder, trackedUnder });
