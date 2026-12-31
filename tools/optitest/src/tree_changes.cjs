// src/tree_changes.cjs

/**
 * ==============================================================================
 * MODULE: Changes Beyond The Content
 * DESCRIPTION:
 * Says which changes between two commits no record of reads can speak for: the files
 * that came or went, and the links that lead elsewhere.
 *
 * FEATURES & RATIONALE:
 * 1. A check that lists a folder, or asks whether a file is there, opens nothing it
 *    does not find: its record names no file that comes later.
 * 2. A trace names the file a link leads to, never the link: a link that now leads
 *    elsewhere may change what any check reads.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const { isolatedGitEnvironment } = require('./git_environment.cjs');

// The mode Git gives a link.
const LINK = '120000';

/**
 * The files that came or went, or are links, among those changed between two commits.
 * @param {string} root Checkout.
 * @param {string} range Two commits, as git diff takes them.
 * @returns {string[]} Repository-relative paths; a moved file counts at both places.
 */
function unrecordedChanges(root, range) {
	const args = ['diff', '--raw', '--no-renames', '--no-abbrev', '-z', '--end-of-options', range];
	const fields = execFileSync('git', args, {
		cwd: root,
		env: isolatedGitEnvironment(),
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY,
		windowsHide: true
	}).split('\0');
	const unrecorded = [];
	// Each change is ":old-mode new-mode old new status", then its path.
	for (let at = 0; at + 1 < fields.length; at += 2) {
		const [before, after, , , status] = fields[at].slice(1).split(' ');
		if (status !== 'M' || before === LINK || after === LINK) unrecorded.push(fields[at + 1]);
	}
	return unrecorded;
}

module.exports = { unrecordedChanges };
