// tools/test/lib/isolated-git-env.cjs

/**
 * ==============================================================================
 * MODULE: Isolated Git Environment for Fixture Repositories
 * DESCRIPTION:
 * Git runs its hooks with variables that point at the repository being
 * committed or pushed (GIT_DIR, GIT_INDEX_FILE, GIT_WORK_TREE, ...). A gate
 * started by a hook inherits them, and a fixture's `git init` or `git config`
 * with cwd set to a temporary folder then acts on the real repository: on
 * 2026-12-16 a pre-push run left core.hooksPath pointing at a deleted temp
 * folder and core.bare=true in the shared checkout.
 *
 * FEATURES & RATIONALE:
 * 1. One list. Every variable that redirects which repository, work tree,
 *    index or object store Git uses is dropped; the rest of the environment
 *    (PATH, identity, GIT_CONFIG_* trust entries) is kept.
 * 2. Two shapes. isolatedGitEnv() returns a copy for one spawn's `env`;
 *    isolateProcessGitEnv() strips the current process once, so every child a
 *    test or a gate runner starts inherits the isolated environment.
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
function isolatedGitEnv(environment = process.env) {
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
function isolateProcessGitEnv() {
	const removed = [];
	for (const name of Object.keys(process.env)) {
		if (!REDIRECTING.includes(name.toUpperCase())) continue;
		delete process.env[name];
		removed.push(name);
	}
	return removed;
}

module.exports = { REDIRECTING, isolatedGitEnv, isolateProcessGitEnv };
