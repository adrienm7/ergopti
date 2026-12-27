// tools/ci/release/managed-ollama-toolchain.cjs
'use strict';

/**
 * ============================================================================
 * MODULE: Managed Ollama Cell Toolchain
 * DESCRIPTION:
 * Whether a managed Ollama cell holds the paths its toolchain step writes, and
 * if not, what stopped it. The receiving step runs after a failure and that one
 * does not: an evidence file GitHub's artifact service refused once ended there
 * as « The "path" argument must be of type string. Received undefined ».
 * ============================================================================
 */

// All but the last are written to the job by its toolchain step.
const PATH_VARIABLES = [
	'ERGOPTI_OLLAMA_ASSET',
	'ERGOPTI_OLLAMA_CATALOGUE',
	'ERGOPTI_OLLAMA_BUILD_ROOT',
	'RUNNER_TEMP'
];

/** The variables a cell's paths come from, those not set only. */
function missingPaths(environment) {
	return PATH_VARIABLES.filter((name) => !environment[name]);
}

/**
 * Refuses a cell whose toolchain step never ran, and names the first step that failed.
 * @param {object} environment
 * @param {() => Promise<{steps?: {name: string, conclusion: string|null}[]}|undefined>} readCell
 *   Reads the cell as GitHub lists it, only when a path is missing.
 */
async function requireToolchain(environment, readCell) {
	const missing = missingPaths(environment);
	if (missing.length === 0) return;
	const steps = (await readCell())?.steps ?? [];
	const failed = steps.find((step) => step.conclusion === 'failure');
	const cause = failed
		? `The first step that failed is « ${failed.name} »; if it only uploads a file, GitHub refused the upload and nothing here was tested.`
		: 'GitHub lists no failed step before this one.';
	throw new Error(
		`${missing.join(', ')} not set: the toolchain step of this cell did not run. ${cause}`
	);
}

module.exports = { missingPaths, requireToolchain };
