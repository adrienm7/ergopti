// tools/test/lib/ci-git-reads.cjs

/**
 * ==============================================================================
 * MODULE: Git Reads Of The Workflows
 * DESCRIPTION:
 * What the tests of the workflows expect where a step reads the Git remote: each
 * such read goes through one script, which tries it again after an outage.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');

/** What stands before a Git read, so that an outage is tried again. */
const RETRY = `bash ${repoPaths.rel('tools.ci')}/runner/retry-network.sh `;

const CHECK_IDENTITY = `node ${repoPaths.rel('tools.lint')}/check-commit-identity.cjs --range "$base..HEAD"`;

/** The step of the plan that checks who signs the commits of a push. */
const IDENTITY_STEP =
	'set -euo pipefail\n# The checkout is shallow; a blobless fetch gives the commit graph cheaply.\n' +
	RETRY +
	'git fetch --no-tags --filter=blob:none --unshallow origin\nif [ "$EVENT_NAME" = pull_request ]; then\n  base="$PR_BASE"\nelif [ "$EVENT_NAME" = push ] && [ -n "$PUSH_BEFORE" ] && ! printf \'%s\' "$PUSH_BEFORE" | grep -qE \'^0+$\'; then\n  base="$PUSH_BEFORE"\nelse\n  base="$(git merge-base origin/dev HEAD)"\nfi\n# A worker branch may still await the coordinator\'s author rewrite, so\n# only a push to dev or main fails here; other runs keep their proof.\nif [ "$EVENT_NAME" = push ] && { [ "$GITHUB_REF" = refs/heads/dev ] || [ "$GITHUB_REF" = refs/heads/main ]; }; then\n  ' +
	CHECK_IDENTITY +
	'\nelif ! ' +
	CHECK_IDENTITY +
	'; then\n  echo "::warning::Commits authored as an AI assistant must be rewritten before they reach dev."\nfi\n';

module.exports = { IDENTITY_STEP, RETRY };
