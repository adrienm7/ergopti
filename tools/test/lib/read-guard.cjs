// tools/test/lib/read-guard.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of The Files The JS Checks Read
 * DESCRIPTION:
 * Refuses a check that opens a repository file no selection would run it for. A
 * push that changed the file would not run the check, and dev alone would see it
 * fail: on 2026-12-24 the Studio markup check had read a page of a small folder
 * its record left out, and 752 of 863 checks had such a hole.
 *
 * FEATURES & RATIONALE:
 * 1. Judged while the check runs, by the selection the hook uses: the names in its
 *    source, its feature, its record. A complete record costs one lookup a file.
 * 2. On Linux only, where strace makes the record and where CI runs the lots. On
 *    another OS the same check takes other branches and would ask for other files.
 * 3. Node reads every package.json above a script to load it, which says nothing of
 *    the check; one that judges the manifest names it, so its source picks it.
 * 4. A worktree often links the node_modules of the main checkout, whose workspace
 *    links lead to that checkout's packages: such a path is the same file here.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const Scans = require('./check-scans.cjs');

const WATCH = path.join(__dirname, 'read-watch.cjs').split(path.sep).join('/');
// Enough to say which folder or module is missing.
const SHOWN = 5;

/** The folders whose files are the repository's: this checkout, and rationale 4. */
function checkouts() {
	const modules = path.join(REPO_ROOT, 'node_modules');
	const linked = fs.existsSync(modules) ? path.dirname(fs.realpathSync(modules)) : REPO_ROOT;
	return [...new Set([REPO_ROOT, linked])];
}

/**
 * The environment that makes a check and its Node children write what they read.
 * @param {string} folder Existing folder of the lists.
 * @param {NodeJS.ProcessEnv} [environment]
 * @returns {NodeJS.ProcessEnv}
 */
function watchedEnvironment(folder, environment = process.env) {
	return {
		...environment,
		ERGOPTI_READ_WATCH: folder,
		ERGOPTI_READ_WATCH_ROOTS: checkouts().join(path.delimiter),
		NODE_OPTIONS: [environment.NODE_OPTIONS, `--require "${WATCH}"`].filter(Boolean).join(' ')
	};
}

/** Every path the lists of a folder hold. */
function watchedReads(folder) {
	const files = new Set();
	for (const name of fs.readdirSync(folder).filter((entry) => entry.endsWith('.json')))
		for (const file of JSON.parse(fs.readFileSync(path.join(folder, name)))) files.add(file);
	return [...files];
}

/**
 * The files Git lists: the tracked ones, unless told otherwise.
 * @param {string[]} [kinds] Options of git ls-files.
 */
function trackedFiles(kinds = []) {
	const listed = execFileSync('git', ['ls-files', '-z', ...kinds], {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY
	});
	return new Set(listed.split('\0').filter(Boolean));
}

/** Whether reading a file says something of the check (rationale 3). */
const isRead = (file) => path.posix.basename(file) !== 'package.json';

/**
 * The first files a check read that would not run it once changed.
 * @param {object} check Inventory check.
 * @param {string[]} files Repo-relative paths it read.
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

/** What a refused check prints. */
const refusal = (check, omitted) =>
	[
		`${check.id} read files whose change would not run it:`,
		...omitted.map((file) => `  ${file}`),
		`Its record of what it reads is incomplete. Run: npm run record:check-scans -- ${check.id}`
	].join('\n');

/**
 * The guard of one suite run.
 * @param {string} directory Folder of the run's own files.
 * @returns {{environment: (check: object) => NodeJS.ProcessEnv,
 *   refusalOf: (check: object) => string|null}|null} Null on an OS it does not judge.
 */
function createReadGuard(directory, platform = process.platform) {
	if (platform !== 'linux') return null;
	const folderOf = (check) => path.join(directory, 'reads', check.id);
	const named = new Map();
	let tracked = null;
	// The record answers for nearly every file; the planner, for one it leaves out.
	const selects = (check, file) => {
		if (Scans.isRecordedRead(check.id, file)) return true;
		if (!named.has(file)) {
			// Loaded late: a run whose records are complete never needs it.
			const { changeCheckIds } = require('../verify-change.cjs');
			named.set(
				file,
				changeCheckIds([file], () => '')
			);
		}
		return named.get(file).has(check.id);
	};
	return {
		environment(check) {
			fs.mkdirSync(folderOf(check), { recursive: true });
			return watchedEnvironment(folderOf(check));
		},
		refusalOf(check) {
			if (check.always === true) return null;
			const reads = watchedReads(folderOf(check));
			fs.rmSync(folderOf(check), { recursive: true });
			tracked ??= trackedFiles();
			const omitted = omittedReads(check, reads, { tracked, selects });
			return omitted.length === 0 ? null : refusal(check, omitted);
		}
	};
}

module.exports = {
	checkouts,
	createReadGuard,
	isRead,
	omittedReads,
	trackedFiles,
	watchedEnvironment,
	watchedReads
};
