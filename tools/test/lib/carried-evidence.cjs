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
 * 3. Only what gate-evidence.cjs records counts: a unit that ran and passed, on
 *    this very host, less than a day ago. The log names the commit it comes from.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');

// A change to one of these may move any verdict without any test naming it.
const MOVES_EVERYTHING = ['package-lock.json', '.node-version'];
const RUNNERS = `${repoPaths.rel('tools.test')}/run-`;
const movesEverything = (file) => MOVES_EVERYTHING.includes(file) || file.startsWith(RUNNERS);
// A check that asks Git about commits: another commit is another answer.
const READS_HISTORY =
	/\bgit\w*\([^)\n]{0,80}'(?:log|merge-base|rev-list|for-each-ref)'|\['(?:log|merge-base|rev-list|for-each-ref)',\s*'-|git (?:log|merge-base|rev-list) |VERIFY_CHANGE_SCOPE|refs\/remotes\//;
// Older commits than this are far from the one under test: they would keep little.
const MAX_EARLIER = 5;
// Judging a commit plans the selection of all that changed since. Past this many files
// it reaches nearly everything, and the plans of a move of 3,300 files took sixteen of
// the twenty minutes of its push (2026-12-30): running again is shorter.
const MAX_CHANGED = 500;

/** A source without its comment lines, which quote commands they do not run. */
const codeOf = (source) => source.replace(/^\s*(?:\*|\/\/|\/\*).*$/gm, '');

/** Whether a check asks Git about the commits of the repository. */
function readsHistory(check, sourcesOf) {
	return sourcesOf(check).some(({ source }) => READS_HISTORY.test(codeOf(source)));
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
 * Finds, for each unit, the newest earlier commit it passed on that nothing since
 * reaches.
 * @param {object} options
 * @param {{commit: string, units: object}[]} options.earlier Records, newest first.
 * @param {string[]} options.files Changed files of the range under test.
 * @param {(commit: string) => string[]|null} options.changedSince Files that differ
 *   from a commit, or null when this checkout does not have it.
 * @param {(commit: string, files: string[]) => (gate: string, unit: string) => boolean} options.reached
 * @returns {(gate: string, units: string[]) => Map<string, string>} Unit to commit.
 */
function createCarrier({ earlier, files, changedSince, reached }) {
	const candidates = earlier.slice(0, MAX_EARLIER).map(({ commit, units }) => {
		let judged = null;
		const judge = () => {
			if (judged) return judged;
			const changed = changedSince(commit);
			const isFar = changed === null || changed.length > MAX_CHANGED;
			judged = { changed, isReached: isFar ? () => true : reached(commit, changed) };
			return judged;
		};
		return { commit, units, judge };
	});
	return (gate, wanted) => {
		const found = new Map();
		for (const { commit, units, judge } of candidates) {
			const open = wanted.filter((unit) => !found.has(unit));
			for (const entry of units[gate] || []) {
				const kept = open.filter((unit) => entry.units.includes(unit));
				if (kept.length === 0) continue;
				const { changed, isReached } = judge();
				// Some checks look at the changed files only: every file asked about
				// was in that run, or has changed since and selects what reads it.
				const seen = new Set([...entry.files, ...(changed ?? [])]);
				if (!files.every((file) => seen.has(file))) continue;
				for (const unit of kept) if (!isReached(gate, unit)) found.set(unit, commit);
			}
		}
		return found;
	};
}

/**
 * What createCarrier asks, answered by the planner's own selection.
 * @param {object} planner checks (the JS inventory), sourcesOf, ownerOf (the gate that
 *   covers another), and verify-change's changedFiles, diffTextReader, selectPushGates and
 *   changeCheckIds.
 * @returns {{changedSince: Function, reached: Function}}
 */
function selectionSince({ checks, sourcesOf, ownerOf, ...planner }) {
	const isAlwaysRun = (id) => {
		const check = checks.find((one) => one.id === id);
		return !check || check.always === true || readsHistory(check, sourcesOf);
	};
	return {
		changedSince(commit) {
			try {
				return planner.changedFiles(`${commit}..HEAD`);
			} catch {
				// The commit was rewritten away and collected: it proves nothing here.
				return null;
			}
		},
		reached(commit, changed) {
			const changedText = planner.diffTextReader(`${commit}..HEAD`);
			return reachOf(
				changed,
				planner.selectPushGates(changed, { changedText }),
				planner.changeCheckIds(changed, changedText),
				{ isAlwaysRun, ownerOf }
			);
		}
	};
}

module.exports = { MAX_CHANGED, createCarrier, reachOf, readsHistory, selectionSince };
