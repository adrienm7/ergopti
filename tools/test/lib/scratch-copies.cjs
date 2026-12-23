// tools/test/lib/scratch-copies.cjs

/**
 * ==============================================================================
 * MODULE: Scratch Copies of the Repository
 * DESCRIPTION:
 * Removes the copies of the source tree a test makes in the temporary folder
 * once it ends, and keeps the small files beside them (receipts, transcripts).
 *
 * FEATURES & RATIONALE:
 * 1. A copy says nothing its commit does not: the receipts name that commit, so
 *    evidence stays complete while a run gives back up to 1.2 GB of disk.
 * 2. Every end counts: a refused or crashed run left the same copies as a
 *    passing one, and a few of them filled a machine's disk.
 * 3. A failed removal throws. A copy left behind silently is the original bug.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** Windows can hold a file of a just ended Git child for a moment. */
const REMOVAL_RETRIES = 5;

/**
 * Removes the named copies of a scratch folder; one never made is no error.
 * @param {string} scratch Absolute scratch folder, owned by the caller.
 * @param {string[]} names Folder names directly below it.
 */
function discardCopies(scratch, names) {
	for (const name of names)
		fs.rmSync(path.join(scratch, name), {
			recursive: true,
			force: true,
			maxRetries: REMOVAL_RETRIES
		});
}

/**
 * Removes every folder of a scratch folder when the process ends, however it
 * ends, and keeps its files.
 * @param {string} scratch Absolute scratch folder, owned by the caller.
 */
function discardFoldersAtExit(scratch) {
	process.on('exit', () => {
		const folders = fs
			.readdirSync(scratch, { withFileTypes: true })
			.filter((entry) => entry.isDirectory());
		discardCopies(
			scratch,
			folders.map((entry) => entry.name)
		);
	});
}

module.exports = { discardCopies, discardFoldersAtExit };
