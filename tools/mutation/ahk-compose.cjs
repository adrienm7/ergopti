// tools/mutation/ahk-compose.cjs

/**
 * ==============================================================================
 * MODULE: Composition Of The Batches
 * DESCRIPTION:
 * Shares the mutants of one source between processes by the time their tests cost.
 *
 * FEATURES & RATIONALE:
 * 1. A process first tries each test no earlier one tried, so what it costs is the
 *    union of the tests of its mutants. Those that meet the same tests go together:
 *    each one more is free there, and would pay them all again elsewhere.
 * 2. What a process learned of a mutant is lost when the run stops before its end,
 *    so a process takes no more mutants once its tests fill its time.
 * ==============================================================================
 */

'use strict';

// Mutants judged by one process, and the test time they may add up to.
const BATCH = 250;
const PAID_MS = 300000;

/** Puts together the jobs that meet the same tests, in the order they first come. */
function groupByTests(jobs, listOf) {
	const numbers = new Map();
	const groups = new Map();
	for (const job of jobs) {
		const tests = listOf(job);
		for (const test of tests) if (!numbers.has(test)) numbers.set(test, numbers.size);
		const key = tests.map((test) => numbers.get(test)).join();
		if (!groups.has(key)) groups.set(key, { tests, jobs: [] });
		groups.get(key).jobs.push(job);
	}
	return [...groups.values()];
}

/**
 * Shares the jobs of one source between processes.
 * @param {T[]} jobs Mutants to judge.
 * @param {(job: T) => object[]} listOf The tests a job meets.
 * @param {(test: object) => {trial: number, run: number}} priceOf Milliseconds a test
 *   costs once in a process, and for each mutant.
 * @returns {T[][]} One list for each process; no job is left out.
 * @template T
 */
function composeBatches(jobs, listOf, priceOf) {
	const batches = [];
	let [batch, tried, paid] = [[], new Set(), 0];
	for (const { tests, jobs: alike } of groupByTests(jobs, listOf))
		for (const job of alike) {
			const cost = (known) =>
				tests.reduce((total, test) => {
					const { trial, run } = priceOf(test);
					return total + run + (known.has(test) ? 0 : trial);
				}, 0);
			const more = cost(tried);
			if (batch.length === BATCH || (batch.length > 0 && more > 0 && paid + more > PAID_MS)) {
				batches.push(batch);
				[batch, tried, paid] = [[], new Set(), 0];
			}
			paid += batch.length === 0 ? cost(tried) : more;
			batch.push(job);
			tests.forEach((test) => tried.add(test));
		}
	return batch.length > 0 ? [...batches, batch] : batches;
}

module.exports = { BATCH, composeBatches, PAID_MS };
