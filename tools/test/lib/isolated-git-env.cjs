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
 * 1. One list, that of the check runner. Every variable that redirects which repository, work tree,
 *    index or object store Git uses is dropped; the rest of the environment
 *    (PATH, identity, GIT_CONFIG_* trust entries) is kept.
 * 2. Two shapes. isolatedGitEnv() returns a copy for one spawn's `env`;
 *    isolateProcessGitEnv() strips the current process once, so every child a
 *    test or a gate runner starts inherits the isolated environment.
 * ==============================================================================
 */

'use strict';

const {
	REDIRECTING,
	isolatedGitEnvironment,
	isolateProcessGitEnvironment
} = require('../../optitest/src/git_environment.cjs');

module.exports = {
	REDIRECTING,
	isolatedGitEnv: isolatedGitEnvironment,
	isolateProcessGitEnv: isolateProcessGitEnvironment
};
