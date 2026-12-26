// tools/mutation/modules/svelte-site/infrastructure.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Infrastructure Failure
 * DESCRIPTION:
 * A failure of the machine (no browser, a browser that died), told apart from
 * a failed assertion: it proves nothing about a mutant and must not kill it.
 * Also the time a mutant's test is given.
 * ==============================================================================
 */

/** Thrown when the test could not run, whatever the source under test does. */
export class InfrastructureError extends Error {
	/** The exit code of a test file that ended so, which run-tests.mjs reads. */
	static EXIT_CODE = 86;
}

/** A fixed part for a busy machine, and the test's own time so often. */
const GRACE_MS = 15000;
const SLOWDOWN = 5;

/**
 * After how long a mutant's test is stopped.
 * @param {number} ms How long the test takes without a mutant, fractions included.
 * @returns {number} Whole milliseconds: a process timeout refuses a fraction.
 */
export function timeLimit(ms) {
	return Math.ceil(GRACE_MS + SLOWDOWN * ms);
}
