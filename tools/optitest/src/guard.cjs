// src/guard.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of What The Checks Read
 * DESCRIPTION:
 * Refuses a check that opens a repository file no selection would run it for: a push
 * that changed the file would not run the check, and nobody would see it fail.
 *
 * FEATURES & RATIONALE:
 * 1. Judged while the check runs, by the selection a push uses. A complete record
 *    costs one lookup a file.
 * 2. On Linux only, where strace makes the record. On another system the same check
 *    takes other branches and would ask for other files.
 * 3. Node reads every package.json above a script to load it, which says nothing of
 *    the check; one that judges the manifest names it, so its source picks it.
 * 4. A file read through a link is the one the link leads to: that one is changed.
 * 5. A worktree often links the node_modules of the main checkout, whose workspace
 *    links lead to that checkout's packages: such a path is the same file here.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { watchedEnvironment, watchedReads } = require('./watch.cjs');

// Enough to say which folder or module is missing.
const SHOWN = 5;

/**
 * The folders whose files are the repository's: the checkout, and rationale 5.
 * @param {string} root Root of the checkout.
 * @returns {string[]}
 */
function linkedCheckouts(root) {
	const modules = path.join(root, 'node_modules');
	const linked = fs.existsSync(modules) ? path.dirname(fs.realpathSync(modules)) : root;
	return [...new Set([root, linked])];
}

/**
 * The files Git lists: the tracked ones, unless told otherwise.
 * @param {string} root Root of the checkout.
 * @param {string[]} [kinds] Options of git ls-files.
 * @returns {Set<string>}
 */
function trackedFiles(root, kinds = []) {
	const listed = execFileSync('git', ['ls-files', '-z', ...kinds], {
		cwd: root,
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY
	});
	return new Set(listed.split('\0').filter(Boolean));
}

/**
 * The files some paths lead to, the links of the repository followed.
 * @param {string[]} files Repository-relative paths.
 * @param {string[]} roots Folders that hold the repository's files.
 * @param {Set<string>} tracked A tracked path is its own file.
 * @returns {string[]}
 */
function followed(files, roots, tracked) {
	return files.flatMap((file) => {
		if (tracked.has(file)) return [file];
		const present = roots.map((root) => path.join(root, file)).find((at) => fs.existsSync(at));
		if (!present) return [file];
		const real = fs.realpathSync(present);
		const root = roots.find((folder) => real.startsWith(folder + path.sep));
		return root
			? [
					real
						.slice(root.length + 1)
						.split(path.sep)
						.join('/')
				]
			: [];
	});
}

/** Whether reading a file says something of the check (rationale 3). */
const isRead = (file) => path.posix.basename(file) !== 'package.json';

/**
 * The first files a check read that would not run it once changed.
 * @param {{id: string, args: string[]}} check
 * @param {string[]} files Repository-relative paths it read.
 * @param {{tracked: Set<string>, selects: (check: object, file: string) => boolean}} repository
 * @returns {string[]}
 */
function omittedReads(check, files, { tracked, selects }) {
	const omitted = [];
	for (const file of files) {
		if (!tracked.has(file) || !isRead(file) || check.args.includes(file)) continue;
		if (!selects(check, file)) omitted.push(file);
		if (omitted.length === SHOWN) break;
	}
	return omitted;
}

/**
 * The guard of one run.
 * @param {object} options
 * @param {string} options.root Root of the checkout.
 * @param {string} options.folder Folder of the run's own files.
 * @param {(check: object, file: string) => boolean} options.selects Whether a change of
 *   the file would run the check.
 * @param {string} options.recordCommand What makes the record of a check again; its id
 *   follows.
 * @param {string} [options.platform] System the run is on.
 * @returns {{environment: (check: object) => NodeJS.ProcessEnv, refusalOf: (check: object) => string|null}|null}
 *   Null on a system it does not judge. A check marked `always` runs for every change,
 *   so nothing it reads is omitted.
 */
function createGuard({ root, folder, selects, recordCommand, platform = process.platform }) {
	if (platform !== 'linux') return null;
	const folderOf = (check) => path.join(folder, 'reads', check.id);
	let tracked = null;
	return {
		environment(check) {
			fs.mkdirSync(folderOf(check), { recursive: true });
			return watchedEnvironment(folderOf(check), linkedCheckouts(root));
		},
		refusalOf(check) {
			if (check.always === true) return null;
			const reads = watchedReads(folderOf(check));
			fs.rmSync(folderOf(check), { recursive: true });
			tracked ??= trackedFiles(root);
			const files = followed(reads, linkedCheckouts(root), tracked);
			const omitted = omittedReads(check, files, { tracked, selects });
			if (omitted.length === 0) return null;
			return [
				`${check.id} read files whose change would not run it:`,
				...omitted.map((file) => `  ${file}`),
				`Its record of what it reads is incomplete. Run: ${recordCommand} ${check.id}`
			].join('\n');
		}
	};
}

module.exports = { createGuard, isRead, linkedCheckouts, omittedReads, trackedFiles };
