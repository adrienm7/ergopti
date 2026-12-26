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
 *    so a process takes no more mutants once their runs fill its time, or once the
 *    next one would bring too many tests nobody tried.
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
 * @param {number} [most] The milliseconds a mutant may take there.
 * @returns {T[][]} One list for each process; no job is left out.
 * @template T
 */
function composeBatches(jobs, listOf, priceOf, most = Infinity) {
	const batches = [];
	const empty = () => ({ jobs: [], tried: new Set(), trials: 0, runs: 0 });
	let batch = empty();
	const costs = (tests) => {
		let [trials, runs] = [0, 0];
		for (const test of tests) {
			const { trial, run } = priceOf(test);
			if (!batch.tried.has(test)) trials += trial;
			runs += run;
		}
		return { trials, runs: Math.min(runs, most) };
	};
	// The tries already paid cost the next mutant nothing: they never close a process.
	const isFull = ({ trials, runs }) =>
		batch.jobs.length === BATCH ||
		(trials > 0 && batch.trials + trials > PAID_MS) ||
		(runs > 0 && batch.runs + runs > PAID_MS);
	for (const { tests, jobs: alike } of groupByTests(jobs, listOf))
		for (const job of alike) {
			let more = costs(tests);
			if (batch.jobs.length > 0 && isFull(more)) {
				batches.push(batch.jobs);
				batch = empty();
				more = costs(tests);
			}
			batch.trials += more.trials;
			batch.runs += more.runs;
			batch.jobs.push(job);
			tests.forEach((test) => batch.tried.add(test));
		}
	return batch.jobs.length > 0 ? [...batches, batch.jobs] : batches;
}

module.exports = { BATCH, composeBatches, PAID_MS };
