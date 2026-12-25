// tools/test/support/mutant-sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Mutant Sandbox
 * DESCRIPTION:
 * Carries Stryker's active mutant into a context that has no process object.
 *
 * FEATURES & RATIONALE:
 * 1. Instrumented code asks globalThis for the active mutant and falls back to
 *    process.env. A vm context or a browser page has neither, so a test that runs
 *    a page script there would let every mutant survive unexercised.
 * ==============================================================================
 */

'use strict';

const ACTIVE_MUTANT_VARIABLE = '__STRYKER_ACTIVE_MUTANT__';

/**
 * Hands the active mutant to a sandbox before vm.createContext().
 * @param {object} sandbox The globals of the future context.
 * @returns {object} The same object.
 */
function withMutant(sandbox) {
	// Read the runner's own namespace first: under a runner that activates a
	// mutant in-process, the environment variable is not set.
	const id =
		globalThis.__stryker__?.activeMutant ?? process.env[ACTIVE_MUTANT_VARIABLE] ?? undefined;
	if (id !== undefined) sandbox.__stryker__ = { activeMutant: id };
	return sandbox;
}

module.exports = { withMutant };
