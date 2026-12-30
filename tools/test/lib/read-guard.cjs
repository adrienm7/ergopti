// tools/test/lib/read-guard.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of The Files The JS Checks Read
 * DESCRIPTION:
 * Tells the guard of the check runner which files run a JS check here: the names in
 * its source, its feature and its record, as the push hook selects them.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-24 the Studio markup check had read a page of a small folder its record
 * left out, and 752 of 863 checks had such a hole.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT } = require('#paths');
const Scans = require('./check-scans.cjs');
const Guard = require('../../optitest/src/guard.cjs');
const Watch = require('../../optitest/src/watch.cjs');

/**
 * The guard of one suite run.
 * @param {string} folder Folder of the run's own files.
 * @param {string} [platform] System the run is on.
 * @returns {ReturnType<typeof Guard.createGuard>}
 */
function createReadGuard(folder, platform = process.platform) {
	const named = new Map();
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
	const recordCommand = 'npm run record:check-scans --';
	return Guard.createGuard({ root: REPO_ROOT, folder, selects, recordCommand, platform });
}

module.exports = {
	checkouts: () => Guard.linkedCheckouts(REPO_ROOT),
	createReadGuard,
	isRead: Guard.isRead,
	omittedReads: Guard.omittedReads,
	trackedFiles: (kinds) => Guard.trackedFiles(REPO_ROOT, kinds),
	watchedEnvironment: (folder) =>
		Watch.watchedEnvironment(folder, Guard.linkedCheckouts(REPO_ROOT)),
	watchedReads: Watch.watchedReads
};
