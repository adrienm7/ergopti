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
 * 4. A Lua test file whose run was observed is judged by the files it opened, itself
 *    and in the programs it started (opened_files.cjs), not by its feature.
 * 5. Only what gate-evidence.cjs records counts: a unit that ran and passed, on
 *    this very host, less than a day ago. The log names the commit it comes from.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');
const { createCarrier } = require('../../optitest/src/carrier.cjs');
const Unseen = require('../../optitest/src/unseen.cjs');
const { WHOLE } = require('./gate-evidence.cjs');

// A change to one of these may move any verdict without any test naming it.
const MOVES_EVERYTHING = ['package-lock.json', '.node-version'];
const RUNNERS = [
	`${repoPaths.rel('tools.test')}/run-`,
	`${repoPaths.rel('tools', 'optitest', 'src')}/`,
	`${repoPaths.rel('tools.test')}/lib/lua-shards.cjs`
];
const movesEverything = (file) =>
	MOVES_EVERYTHING.includes(file) || RUNNERS.some((start) => file.startsWith(start));
// verify-change tells its checks the changed files through it.
const ASKS_CHANGE = /VERIFY_CHANGE_SCOPE/;

/** Whether a source reads what no record of its files can say. */
const readsUnseen = (source) =>
	Unseen.readsUnseen(source) || ASKS_CHANGE.test(Unseen.codeOf(source));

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
			const movesAll = changed.some(movesEverything);
			return (gate, unit, opened) => {
				if (gate !== 'js' && isHistorian(unit)) return true;
				// What the unit itself opened says more than what its feature may touch.
				if (opened) return movesAll || changed.some((file) => opened.has(file));
				return isReached(gate, unit);
			};
		}
	};
}

module.exports = { createCarrier, reachOf, readsUnseen, selectionSince };
