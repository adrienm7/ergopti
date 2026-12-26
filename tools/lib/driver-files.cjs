// tools/lib/driver-files.cjs

/**
 * ==============================================================================
 * MODULE: Files Of The Drivers
 * DESCRIPTION:
 * The one place where a check lists the files of a driver, its tests included:
 * from the disk (filesUnder) or from Git (trackedUnder).
 *
 * FEATURES & RATIONALE:
 * 1. A driver test may sit beside the module it covers instead of the driver's own
 *    tests folder. A trial that moved fourteen left 43 checks green while they had
 *    stopped reading them, because each walked the folders with its own code
 *    (2026-12-25). The place of the tests is now this module's to know.
 * 2. test-driver-files-single-list.cjs refuses a check that lists them itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('./repo-paths.cjs');
const { gitPaths } = require('./git-paths.cjs');

/**
 * Every file below a folder, in the order the disk lists them. A symbolic link is
 * a file, never a folder to enter.
 * @param {string} directory Absolute folder; a missing one throws.
 * @param {(name: string, full: string) => boolean} [skips] Whether a folder is left out.
 * @returns {string[]} Absolute paths.
 */
function filesUnder(directory, skips = () => false) {
	const files = [];
	const walk = (folder) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			const full = path.join(folder, entry.name);
			if (!entry.isDirectory()) files.push(full);
			else if (!skips(entry.name, full)) walk(full);
		}
	};
	walk(directory);
	return files;
}

/**
 * The files Git knows below some folders.
 * @param {string[]} prefixes Repo-relative folders or files.
 * @param {{root?: string, untracked?: boolean}} [options] Another checkout, and whether
 *   the new files Git does not ignore count too.
 * @returns {string[]} Repo-relative POSIX paths.
 */
function trackedUnder(prefixes, { root = REPO_ROOT, untracked = false } = {}) {
	const kinds = untracked ? ['--cached', '--others', '--exclude-standard'] : ['--cached'];
	return gitPaths(root, ['ls-files', '-z', ...kinds, '--', ...prefixes]);
}

module.exports = Object.freeze({ filesUnder, trackedUnder });
