// src/carrier.cjs

/**
 * ==============================================================================
 * MODULE: Results Carried Between Commits
 * DESCRIPTION:
 * Keeps for a commit what already passed on an earlier one, when nothing changed
 * since reaches it.
 *
 * FEATURES & RATIONALE:
 * 1. A correction after a refusal touches a few files: what they cannot reach has no
 *    reason to run again.
 * 2. When unsure, it runs again. What reaches a unit is asked of the selection that
 *    decides what a change must run at all.
 * ==============================================================================
 */

'use strict';

// Older commits than this are far from the one under test: they would keep little.
const MAX_EARLIER = 5;
// Judging a commit selects again for all that changed since. Past this many files that
// reaches nearly everything, and takes longer than running it: 16 of the 20 minutes of
// a push that moved 3,300 files.
const MAX_CHANGED = 500;

/**
 * Finds, for each unit, the newest earlier commit it passed on that nothing since
 * reaches.
 * @param {object} options
 * @param {{commit: string, units: object, openedBy?: (gate: string, unit: string) => Set<string>|null}[]} options.earlier
 *   Records, newest first, with the files each unit opened when they are known.
 * @param {string[]} options.files Changed files of the range under test.
 * @param {(commit: string) => string[]|null} options.changedSince Files that differ
 *   from a commit, or null when this checkout does not have it.
 * @param {(commit: string, files: string[]) => (gate: string, unit: string, opened: Set<string>|null) => boolean} options.reached
 * @param {(gate: string, unit: string) => boolean} [options.isBound] Whether a unit looks at
 *   the changed files alone; every one does unless told otherwise.
 * @returns {(gate: string, units: string[]) => Map<string, string>} Unit to commit.
 */
function createCarrier({ earlier, files, changedSince, reached, isBound = () => true }) {
	const candidates = earlier
		.slice(0, MAX_EARLIER)
		.map(({ commit, units, openedBy = () => null }) => {
			let judged = null;
			const judge = () => {
				if (judged) return judged;
				const changed = changedSince(commit);
				const isFar = changed === null || changed.length > MAX_CHANGED;
				judged = { changed, isReached: isFar ? () => true : reached(commit, changed) };
				return judged;
			};
			return { commit, units, openedBy, judge };
		});
	return (gate, wanted) => {
		const found = new Map();
		for (const { commit, units, openedBy, judge } of candidates) {
			const open = wanted.filter((unit) => !found.has(unit));
			for (const entry of units[gate] || []) {
				const kept = open.filter((unit) => entry.units.includes(unit));
				if (kept.length === 0) continue;
				const { changed, isReached } = judge();
				// For a unit bound to the changed files, every file asked about was in
				// that run, or has changed since and selects what reads it.
				const seen = new Set([...entry.files, ...(changed ?? [])]);
				const isSeen = files.every((file) => seen.has(file));
				for (const unit of kept)
					if ((isSeen || !isBound(gate, unit)) && !isReached(gate, unit, openedBy(gate, unit)))
						found.set(unit, commit);
			}
		}
		return found;
	};
}

module.exports = { MAX_CHANGED, createCarrier };
