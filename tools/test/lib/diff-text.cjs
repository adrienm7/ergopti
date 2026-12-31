// tools/test/lib/diff-text.cjs

/**
 * ==============================================================================
 * MODULE: The Changed Lines Of A File
 * DESCRIPTION:
 * Reads what a change adds to and removes from one file, for the choice of the
 * tests it needs: the rows of a shared data file name what they concern.
 *
 * FEATURES & RATIONALE:
 * 1. A TOML row says little by itself: « default = "none" » stands in hundreds
 *    of tables. The heading of each table that changed comes with its lines, as
 *    a line of context.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const { REPO_ROOT } = require('#paths');

const OUTPUT_LIMIT = 1 << 26;
// More lines of context than any file has, so that each heading is in the diff.
const WHOLE_FILE = 1 << 24;
const HEADING = /^[ +-]\[/;

/**
 * Keeps the added and removed lines of a diff, and the headings they stand under.
 * @param {string} diff What git printed for one file, the whole file as context for TOML.
 * @returns {string} One line each, with the mark git gave it.
 */
function changedLines(diff) {
	const kept = [];
	let heading = null;
	for (const line of diff.split('\n')) {
		if (/^(\+\+\+|---) /.test(line)) continue;
		if (HEADING.test(line)) heading = line;
		if (!/^[+-]/.test(line)) continue;
		if (heading?.startsWith(' ')) kept.push(heading);
		heading = null;
		kept.push(line);
	}
	return kept.join('\n');
}

/**
 * Reads the changed lines of one file.
 * @param {string|null} range Git range, or null for the working tree.
 * @returns {(file: string) => string} Reader of changedLines().
 */
function diffTextReader(range) {
	return (file) =>
		changedLines(
			execFileSync(
				'git',
				[
					'diff',
					`-U${file.endsWith('.toml') ? WHOLE_FILE : 0}`,
					'--no-color',
					...(range ? ['--end-of-options', range] : ['HEAD']),
					'--',
					file
				],
				{
					cwd: REPO_ROOT,
					encoding: 'utf8',
					maxBuffer: OUTPUT_LIMIT,
					stdio: ['ignore', 'pipe', 'pipe']
				}
			)
		);
}

module.exports = { changedLines, diffTextReader };
