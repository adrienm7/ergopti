// tools/test/lib/python-cache-checkout.cjs

/** A copy of the trees install.sh installs, with Python caches planted in both. */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

// The folders beside the drivers a checkout installation reads.
const READ_ONLY_FOLDERS = ['packages', 'tools'];

/**
 * Lays the installer's sources out as in a checkout.
 * @param {string} installer The real install.sh, in its driver folder.
 * @returns {{installer: string, cleanup: () => void}} The copy's install.sh.
 */
function checkoutWithPythonCaches(installer) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-install-source-'));
	const driver = path.dirname(installer);
	const drivers = path.dirname(driver);
	const copy = path.join(root, path.relative(REPO_ROOT, drivers));
	const trees = [path.basename(driver), '_shared'];
	for (const tree of trees) {
		fs.cpSync(path.join(drivers, tree), path.join(copy, tree), { recursive: true });
		for (const folder of [tree, path.join(tree, 'core')]) {
			const cache = path.join(copy, folder, '__pycache__');
			fs.mkdirSync(cache, { recursive: true });
			fs.writeFileSync(path.join(cache, 'planted.cpython-312.pyc'), 'cache');
		}
	}
	for (const folder of READ_ONLY_FOLDERS)
		fs.symlinkSync(path.join(REPO_ROOT, folder), path.join(root, folder));
	// The installer stamps its copy with the commit of the checkout.
	const gitFolder = execFileSync('git', ['rev-parse', '--absolute-git-dir'], {
		cwd: REPO_ROOT,
		encoding: 'utf8'
	});
	fs.writeFileSync(path.join(root, '.git'), `gitdir: ${gitFolder}`);
	return {
		installer: path.join(copy, path.relative(drivers, installer)),
		cleanup: () => fs.rmSync(root, { recursive: true, force: true })
	};
}

/**
 * Lists the payload files of an installation.
 * @param {string} library Installed library folder.
 * @returns {string[]} Paths relative to it.
 */
function installedPayload(library) {
	return ['linux', '_shared'].flatMap((tree) =>
		fs
			.readdirSync(path.join(library, tree), { recursive: true, withFileTypes: true })
			.filter((entry) => !entry.isDirectory())
			.map((entry) => path.relative(library, path.join(entry.parentPath, entry.name)))
	);
}

module.exports = { checkoutWithPythonCaches, installedPayload };
