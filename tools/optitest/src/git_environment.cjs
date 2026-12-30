// src/git_environment.cjs

/**
 * ==============================================================================
 * MODULE: Git Away From A Hook
 * DESCRIPTION:
 * Git runs its hooks with variables that point at the repository being committed or
 * pushed. A tool started by a hook inherits them, and its own Git calls then act on
 * that repository instead of the folder they are started in.
 *
 * FEATURES & RATIONALE:
 * 1. One list: what redirects the repository, the work tree, the index or the object
 *    store is dropped; PATH, the identity and the trust entries are kept.
 * ==============================================================================
 */

'use strict';

/** The variables that redirect the repository Git acts on (git help environment). */
const REDIRECTING = Object.freeze([
	'GIT_DIR',
	'GIT_WORK_TREE',
	'GIT_INDEX_FILE',
	'GIT_OBJECT_DIRECTORY',
	'GIT_ALTERNATE_OBJECT_DIRECTORIES',
	'GIT_COMMON_DIR',
	'GIT_NAMESPACE',
	'GIT_PREFIX',
	'GIT_CEILING_DIRECTORIES',
	'GIT_DISCOVERY_ACROSS_FILESYSTEM',
	'GIT_QUARANTINE_PATH'
]);

/**
 * Returns a copy of an environment without the repository-redirecting variables.
 * @param {Object<string, string|undefined>} [environment] The base environment.
 * @returns {Object<string, string|undefined>} The isolated copy.
 */
function isolatedGitEnvironment(environment = process.env) {
	const copy = { ...environment };
	for (const name of Object.keys(copy))
		if (REDIRECTING.includes(name.toUpperCase())) delete copy[name];
	return copy;
}

/**
 * Removes the repository-redirecting variables from this process, so every
 * child it starts afterwards inherits an isolated environment.
 * @returns {string[]} The names that were removed.
 */
function isolateProcessGitEnvironment() {
	const removed = [];
	for (const name of Object.keys(process.env)) {
		if (!REDIRECTING.includes(name.toUpperCase())) continue;
		delete process.env[name];
		removed.push(name);
	}
	return removed;
}

module.exports = { REDIRECTING, isolatedGitEnvironment, isolateProcessGitEnvironment };
