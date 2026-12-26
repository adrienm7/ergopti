// tools/mutation/equivalents.cjs

/**
 * ==============================================================================
 * MODULE: Listed Equivalent Mutants
 * DESCRIPTION:
 * Matches the mutants of a run with the entries of its configuration that name
 * them equivalent.
 *
 * FEATURES & RATIONALE:
 * 1. An equivalent mutant is the dearest one: no test kills it, so it meets every
 *    test that enters its code. A run therefore leaves out the ones it can name
 *    without a doubt, says how many, and is not the module's final run.
 * 2. Several mutants can look alike: the same change on the same line, or on two
 *    lines of one text. One entry names them all, so they still run, unless the
 *    entry says which of them it means.
 * 3. A run that checks the list judges them all: an entry whose mutant a test now
 *    kills is stale.
 * ==============================================================================
 */

'use strict';

const NOT_RERUN = 'equivalent, not re-run';

/** What an entry and a mutant are compared by, without the place among those alike. */
const lookOf = ({ file, source, original, replacement }) =>
	[file, source, original, replacement].join('\0');

/**
 * Numbers the mutants that look alike, and says which entries name each one.
 * @param {object[]} mutants Every mutant of the files chosen, in the order of their text.
 * @param {object[]} equivalents The entries; « occurrence » counts from 1.
 */
function nameEquivalents(mutants, equivalents) {
	const alike = new Map();
	for (const mutant of mutants) {
		const look = lookOf({ ...mutant, source: mutant.text });
		if (!alike.has(look)) alike.set(look, []);
		alike.get(look).push(mutant);
	}
	for (const list of alike.values())
		list.forEach((mutant, index) => {
			mutant.entries = [];
			if (list.length > 1) mutant.occurrence = index + 1;
		});
	for (const entry of equivalents) {
		const list = alike.get(lookOf(entry)) || [];
		const named = entry.occurrence === undefined ? list : list.slice(entry.occurrence - 1)[0];
		for (const mutant of [named || []].flat()) {
			mutant.entries.push(entry);
			mutant.sure = [named].flat().length === 1;
		}
	}
}

/** Settles the mutants one entry names without a doubt, so that no lane runs them. */
function leaveOutEquivalents(mutants) {
	for (const mutant of mutants)
		if (mutant.entries.length === 1 && mutant.sure)
			Object.assign(mutant, { state: NOT_RERUN, settled: true });
}

/**
 * Takes the listed equivalents out of the survivors. One the time budget of a mutant
 * cut short stays « not judged », and its entry is not stale for all that.
 * @param {object[]} mutants The judged mutants.
 * @param {object[]} equivalents The entries.
 * @param {string[]} open The states of a mutant no test killed.
 * @returns {object[]} The entries that name none of them: they are stale.
 */
function acceptEquivalents(mutants, equivalents, open) {
	const used = new Set();
	for (const mutant of mutants) {
		if (mutant.state !== NOT_RERUN && !open.includes(mutant.state)) continue;
		if (mutant.entries.length === 0) continue;
		mutant.entries.forEach((entry) => used.add(entry));
		// Out of time, it never met the tests that could prove its entry wrong.
		if (mutant.state !== NOT_RERUN && !mutant.capped) mutant.state = 'equivalent';
	}
	return equivalents.filter((entry) => !used.has(entry));
}

module.exports = { acceptEquivalents, leaveOutEquivalents, nameEquivalents, NOT_RERUN };
