// src/unseen.cjs

/**
 * ==============================================================================
 * MODULE: What No Record Can Say
 * DESCRIPTION:
 * Tells from its source that a check reads more than the files a trace shows: the
 * history, or a copy of the tree.
 *
 * FEATURES & RATIONALE:
 * 1. Another commit is another answer for a check that asks Git about commits.
 * 2. A check that copies the tree, or has Git take files out of a commit, reads them
 *    through the copy: its record holds none of them.
 * ==============================================================================
 */

'use strict';

const READS_HISTORY =
	/\bgit\w*\([^)\n]{0,80}'(?:log|merge-base|rev-list|for-each-ref)'|\['(?:log|merge-base|rev-list|for-each-ref)',\s*'-|git (?:log|merge-base|rev-list) |refs\/remotes\//;
const COPIES_TREE =
	/'(?:show|cat-file|archive|worktree|checkout-index|clone|checkout|stash|read-tree)'|git (?:show|cat-file|archive|worktree|clone) |\b(?:spawn|exec|run)\w*\(\s*'(?:cp|tar|rsync|install)'|(?:^|[\s;&|('"`])(?:cp -|tar -|rsync -)/m;

/** A source without its comment lines, which quote commands they do not run. */
const codeOf = (source) => source.replace(/^\s*(?:\*|\/\/|\/\*).*$/gm, '');

/**
 * Whether a source reads what no record of its files can say.
 * @param {string} source Text of a script.
 * @returns {boolean}
 */
function readsUnseen(source) {
	const code = codeOf(source);
	return READS_HISTORY.test(code) || COPIES_TREE.test(code);
}

module.exports = { codeOf, readsUnseen };
