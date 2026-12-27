// tools/mutation/ahk-confirm.cjs

/**
 * ==============================================================================
 * MODULE: Confirmed Kills
 * DESCRIPTION:
 * Reads how a run of a mutant judged alone ended, and accepts a kill only when it
 * is the mutant's: the same test fails twice with it and passes without it.
 *
 * FEATURES & RATIONALE:
 * 1. A test can fail once by itself on a loaded host. Believed, it kills a mutant
 *    that the next run finds alive.
 * 2. The replays run the same tests together: what a test meets before it is part
 *    of what it judges.
 * ==============================================================================
 */

'use strict';

/** The names of the passed tests of a run. */
const passed = ({ tests }) =>
	new Set(tests.filter(({ status }) => status === 'pass').map(({ test }) => test));

/**
 * How one run ended for the tests watched.
 * @param {{tests: object[], end: string, fatal: boolean, unreadable: boolean}} result
 * @param {Set<string>} names The tests that pass here without the mutant.
 * @returns {{state: string, test: string|null, passed: Set<string>}} test is the
 *   first watched one without a pass, null when none started.
 */
function readOutcome(result, names) {
	const now = passed(result);
	const first = result.tests.find(({ test }) => names.has(test) && !now.has(test));
	const test = result.fatal ? null : (first?.test ?? null);
	const state = () => {
		if (result.end === 'failure' || result.fatal) return 'killed';
		if (result.end === 'limit') return 'timeout';
		if (result.unreadable) return 'invalid';
		return [...names].every((name) => now.has(name)) ? 'survived' : 'lost';
	};
	return { state: state(), test, passed: now };
}

const RED = new Set(['killed', 'timeout', 'lost']);

/**
 * Judges a stage, and confirms what looks like a kill.
 * @param {object} runs names; withMutant(names) and without(names), each the outcome
 *   of one run watching those; tell(test, why), told an unstable test.
 * @returns {Promise<{state: string, test: string|null}>} « killed » or « timeout » once
 *   confirmed, « survived », « invalid », or « unstable » when the test, or the whole
 *   script for a null one, cannot judge this mutant here.
 */
async function confirmKill({ names, withMutant, without, tell }) {
	const first = await withMutant(names);
	if (!RED.has(first.state)) return first;
	const { test } = first;
	const again = await withMutant(names);
	if (again.state === 'survived') {
		if (test !== null) tell(test, 'failed once with the mutant and passed at its replay');
		return again;
	}
	if (!RED.has(again.state) || again.test !== test) {
		if (test !== null) tell(test, 'did not fail again at the replay of the mutant');
		return { state: 'unstable', test };
	}
	// Only the killing test is watched: it must reach its pass.
	const clean = await without(test === null ? names : new Set([test]));
	const green = test === null ? clean.state === 'survived' : clean.passed.has(test);
	if (!green) {
		if (test !== null) tell(test, 'fails without the mutant too');
		return { state: 'unstable', test };
	}
	const state = again.state === 'timeout' ? 'timeout' : 'killed';
	return { state, test };
}

module.exports = { confirmKill, passed, readOutcome };
