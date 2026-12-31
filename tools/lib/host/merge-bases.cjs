// tools/lib/host/merge-bases.cjs

/**
 * ==============================================================================
 * MODULE: Merge Bases
 * DESCRIPTION:
 * Where two branches left each other. Git names one commit when they left once, and
 * several once each took the other in: plain « git merge-base » then prints one of
 * them, and nothing says that it is the closest.
 *
 * FEATURES & RATIONALE:
 * 1. On 2026-12-30 an integration branch and dev had two. From the one Git printed the
 *    branch had changed 14,319 files, from the other 2,005: a CI plan of a second took
 *    25 minutes, and a gate asked every branch for 661 reads that were no news.
 * 2. Each base is a commit both branches hold. So a question about each file is asked
 *    of all of them, and one that needs a single commit is asked of the closest: the
 *    files that differ from it are still all that can change its verdict.
 * ==============================================================================
 */

'use strict';

/**
 * Every commit where two branches left each other.
 * @param {(args: string[]) => string} git Runs Git and returns what it prints.
 * @param {string} one A commit or a ref.
 * @param {string} other Another.
 * @returns {string[]} Their ids, none when they share no history.
 */
const mergeBases = (git, one, other) =>
	git(['merge-base', '--all', one, other]).split('\n').filter(Boolean);

/**
 * The one of them a branch differs from in the fewest files.
 * @param {(args: string[]) => string} git Runs Git and returns what it prints.
 * @param {string} trunk The branch it left.
 * @param {string} head The branch.
 * @returns {string} Its id, an empty text when they share no history.
 */
function nearestMergeBase(git, trunk, head) {
	const bases = mergeBases(git, trunk, head);
	if (bases.length < 2) return bases[0] ?? '';
	const changed = (base) =>
		git(['diff', '--name-only', '--no-renames', '-z', base, head]).split('\0').length;
	return bases
		.map((base) => ({ base, files: changed(base) }))
		.reduce((best, one) => (one.files < best.files ? one : best)).base;
}

module.exports = { mergeBases, nearestMergeBase };
