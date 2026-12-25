// tools/mutation/verdicts.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Verdicts
 * DESCRIPTION:
 * Decides which verdicts of an earlier run still hold, so that a run after a new
 * test only replays the mutants that test can change.
 * ==============================================================================
 */

'use strict';

const DEAD = ['killed', 'timeout'];

/**
 * Whether an earlier verdict still holds for the tests selected now. A killed
 * mutant needs the tests that killed it, unchanged. A survivor needs more: a test
 * it never met may kill it, so every test selected now must have judged it.
 * @param {{state: string, tests: [string, string][]}|undefined} known The verdict, with each test's state.
 * @param {string[]} tests The test files selected now.
 * @param {(file: string) => string} hashOf The state of a test file now.
 */
function holds(known, tests, hashOf) {
	if (!known || !known.tests.every(([file, hash]) => hashOf(file) === hash)) return false;
	const judges = new Set(known.tests.map(([file]) => file));
	return known.state !== 'survived' || tests.every((file) => judges.has(file));
}

/** Reuses the verdicts still valid and returns the mutants left to run. */
function pending(name, lane, mutants, cache) {
	const todo = [];
	for (const mutant of mutants) {
		const settled = mutant.settled || DEAD.includes(mutant.state);
		if (!mutant.lanes.includes(name) || settled) continue;
		const tests = lane.select(mutant.paths, mutant);
		const id = `${name}:${mutant.file}:${mutant.hash}:${mutant.start}:${mutant.end}:${mutant.replacement}`;
		const known = cache.get(id);
		if (holds(known, tests, (file) => lane.hashOf(file)))
			Object.assign(mutant, { state: known.state, tests });
		else if (tests.length > 0) todo.push({ mutant, tests, id });
		else mutant.state = mutant.state || 'uncovered';
	}
	return todo;
}

module.exports = { DEAD, holds, pending };
