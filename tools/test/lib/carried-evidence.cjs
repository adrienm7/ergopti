// tools/test/lib/carried-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Carried Gate Evidence
 * DESCRIPTION:
 * Lets a push keep what already passed on the commit before the fix. A push of
 * 1,300 files was refused after 50 minutes for one misplaced file (2026-12-24);
 * the fix touched five files, and every gate ran again.
 *
 * FEATURES & RATIONALE:
 * 1. A unit that passed on an earlier commit is kept when the files changed since,
 *    both commits compared whole, do not select it. The selection is the one that
 *    decides what a change must run at all: the exact record of what each JS check
 *    reads, and the change impact mapping of the driver tests.
 * 2. When unsure, it runs again: a changed file no test covers gives up its driver
 *    suite, a changed dependency or test runner gives up everything, and the checks
 *    of every change and those that read the history always run.
 * 3. Nor does it trust the record where a record cannot say: a check that copies the
 *    tree always runs, and a file that comes or goes gives up everything.
 * 4. Only what gate-evidence.cjs records counts: a unit that ran and passed, on
 *    this very host, less than a day ago. The log names the commit it comes from.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');
const { createCarrier } = require('../../optitest/src/carrier.cjs');
const { WHOLE } = require('./gate-evidence.cjs');

// A change to one of these may move any verdict without any test naming it.
const MOVES_EVERYTHING = ['package-lock.json', '.node-version'];
const RUNNERS = [
	`${repoPaths.rel('tools.test')}/run-`,
	`${repoPaths.rel('tools', 'optitest', 'src')}/`
];
const movesEverything = (file) =>
	MOVES_EVERYTHING.includes(file) || RUNNERS.some((start) => file.startsWith(start));
// A check that asks Git about commits: another commit is another answer.
const READS_HISTORY =
	/\bgit\w*\([^)\n]{0,80}'(?:log|merge-base|rev-list|for-each-ref)'|\['(?:log|merge-base|rev-list|for-each-ref)',\s*'-|git (?:log|merge-base|rev-list) |VERIFY_CHANGE_SCOPE|refs\/remotes\//;
// A check that copies the tree, or has Git take files out of a commit: the record of what
// it reads holds none of the files that go through the copy.
const COPIES_TREE =
	/'(?:show|cat-file|archive|worktree|checkout-index|clone|checkout|stash|read-tree)'|git (?:show|cat-file|archive|worktree|clone) |\b(?:spawn|exec|run)\w*\(\s*'(?:cp|tar|rsync|install)'|(?:^|[\s;&|('"`])(?:cp -|tar -|rsync -)/m;
/** A source without its comment lines, which quote commands they do not run. */
const codeOf = (source) => source.replace(/^\s*(?:\*|\/\/|\/\*).*$/gm, '');

/** Whether a source reads what no record of its files can say. */
function readsUnseen(source) {
	const code = codeOf(source);
	return READS_HISTORY.test(code) || COPIES_TREE.test(code);
}

/**
 * Which units the changes since an earlier commit reach.
 * @param {string[]} files Files that differ between the two commits.
 * @param {Map<string, {files?: string[], unscoped?: string[]}>} selection The gates
 *   they select on their own.
 * @param {Set<string>} checks The JS checks they select, those of every change included.
 * @param {{isAlwaysRun: (id: string) => boolean, ownerOf: (gate: string) => string|undefined}} rules
 * @returns {(gate: string, unit: string) => boolean} gate is an evidence name.
 */
function reachOf(files, selection, checks, { isAlwaysRun, ownerOf }) {
	if (files.some(movesEverything)) return () => true;
	return (gate, unit) => {
		if (gate === 'js') return checks.has(unit) || isAlwaysRun(unit);
		const selected = selection.get(gate);
		if (!selected) return selection.has(ownerOf(gate));
		if (!Array.isArray(selected.files) || selected.unscoped?.length > 0) return true;
		return selected.files.includes(unit);
	};
}

/**
 * What createCarrier asks, answered by the planner's own selection.
 * @param {object} planner checks (the JS inventory), sourcesOf, ownerOf (the gate that
 *   covers another), readFile (the text of a file, empty when absent), and verify-change's
 *   changedFiles, diffTextReader, selectPushGates and changeCheckIds.
 * @param {(range: string) => string[]} planner.unrecordedChanges tree_changes.cjs.
 * @returns {{changedSince: Function, isBound: Function, reached: Function}}
 */
function selectionSince({ checks, sourcesOf, ownerOf, readFile, unrecordedChanges, ...planner }) {
	const isUnseen = (check) => sourcesOf(check).some(({ source }) => readsUnseen(source));
	const isAlwaysRun = (id) => {
		const check = checks.find((one) => one.id === id);
		return !check || check.always === true || isUnseen(check);
	};
	// A test file whose text asks Git about the commits: their messages, say.
	const isHistorian = (file) => readsUnseen(readFile(file));
	return {
		// A check or a test file that reads no history looks at the commit alone.
		isBound: (gate, unit) =>
			gate === 'js' ? isAlwaysRun(unit) : unit === WHOLE || isHistorian(unit),
		changedSince(commit) {
			try {
				return planner.changedFiles(`${commit}..HEAD`);
			} catch {
				// The commit was rewritten away and collected: it proves nothing here.
				return null;
			}
		},
		reached(commit, changed) {
			const range = `${commit}..HEAD`;
			// What no record can speak for gives up everything (tree_changes.cjs).
			if (unrecordedChanges(range).length > 0) return () => true;
			const changedText = planner.diffTextReader(range);
			const isReached = reachOf(
				changed,
				planner.selectPushGates(changed, { changedText }),
				planner.changeCheckIds(changed, changedText),
				{ isAlwaysRun, ownerOf }
			);
			return (gate, unit) => (gate !== 'js' && isHistorian(unit)) || isReached(gate, unit);
		}
	};
}

module.exports = { createCarrier, reachOf, readsUnseen, selectionSince };
