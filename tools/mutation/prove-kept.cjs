// tools/mutation/prove-kept.cjs

/**
 * ==============================================================================
 * MODULE: Proof Of Kept Kills
 * DESCRIPTION:
 * Runs again, for each kept kill nobody proved, only the test that made it, in a
 * fresh process with only that mutant. A kill that holds is kept as proved; the
 * mutant of another is judged again like a new one.
 *
 * FEATURES & RATIONALE:
 * 1. Until this proof was asked of every kill, a batch of AutoHotkey mutants could
 *    allege a false one: the runs without the mutant left a value in memory, which
 *    the mutant then read (ahk-batch.cjs).
 * 2. One process for each kill costs far less than judging its mutant again.
 * 3. Each answer is kept at once, so a run that is stopped goes on where it was.
 * ==============================================================================
 */

'use strict';

const { identify } = require('./verdicts.cjs');

/**
 * Proves the kept kills of a lane.
 * @param {string} name The lane.
 * @param {object} lane It proves a kill by « proveKill ».
 * @param {object[]} mutants Those of the run: a kept kill nobody proved is « alleged ».
 * @param {{cache: object, each: Function, deadline: number|null}} context
 * @returns {Promise<object[]>} The mutants whose kill did not hold, without a state. The
 *   deadline of the run leaves the others as they were, still alleged.
 */
async function proveKept(name, lane, mutants, { cache, each, deadline }) {
	const alleged = mutants.filter(({ alleged, state }) => alleged && state === 'killed');
	const open = [];
	await each(alleged, async (mutant, worker) => {
		if (deadline && Date.now() > deadline) return;
		const { killer } = mutant;
		const id = identify(name, mutant);
		mutant.alleged = false;
		if (killer && (await lane.proveKill(worker, mutant, killer))) {
			cache.judged(id, 'killed', cache.get(id).tests, killer, true);
			return;
		}
		// A survivor no test has judged: a run that stops here judges it again too.
		cache.judged(id, 'survived', []);
		Object.assign(mutant, { state: undefined, kept: false, killer: undefined });
		open.push(mutant);
	});
	console.log(
		`  ${name}: ${alleged.length} kept kill(s) to prove, ${open.length} did not hold and are judged again`
	);
	return open;
}

module.exports = { proveKept };
