// tools/mutation/modules/svelte-site/infrastructure.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Infrastructure Failure
 * DESCRIPTION:
 * A failure of the machine (no browser, a browser that died), told apart from
 * a failed assertion: it proves nothing about a mutant and must not kill it.
 * ==============================================================================
 */

/** Thrown when the test could not run, whatever the source under test does. */
export class InfrastructureError extends Error {
	/** The exit code of a test file that ended so, which run-tests.mjs reads. */
	static EXIT_CODE = 86;
}
