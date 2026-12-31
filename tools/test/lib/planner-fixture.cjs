// tools/test/lib/planner-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Planner Fixture Dependencies
 * DESCRIPTION:
 * What a scratch copy of verify-change needs beside the files it copies: the
 * feature map module, and the feature folders it reads to know which domains
 * exist. A test that copies the planner spreads PLANNER_DEPENDENCIES into its
 * copy list and calls seedFeatureFolders, so a planner that gains a dependency
 * is fixed here once.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { APP_ROOT, FEATURE_ROOTS } = require('./change-features.cjs');

/** Repository-relative files the planner requires beside the ones it names. */
const PLANNER_DEPENDENCIES = Object.freeze([
	repoPaths.rel('tools.test', 'lib/change-features.cjs'),
	repoPaths.rel('tools.lib', 'drivers/driver-files.cjs'),
	repoPaths.rel('tools.lib', 'drivers/driver-tests.cjs'),
	repoPaths.rel('tools.test', 'lib/js-feature-inventory.cjs'),
	repoPaths.rel('tools.test', 'lib/check-scans.cjs'),
	repoPaths.rel('tools.test', 'lib/check-sources.cjs'),
	repoPaths.rel('tools.test', 'lib/isolated-git-env.cjs'),
	repoPaths.rel('tools.test', 'lib/change-verdict.cjs'),
	repoPaths.rel('tools.test', 'lib/host-prerequisites.cjs'),
	repoPaths.rel('tools.test', 'lib/chromium-executable.cjs'),
	repoPaths.rel('tools.test', 'lib/host-capabilities.cjs'),
	// The site and rename drill gates, and the filters of the workflow they follow.
	repoPaths.rel('tools.test', 'lib/dev-push-gates.cjs'),
	repoPaths.rel('tools.ci', 'scope/page-sources.cjs'),
	repoPaths.rel('tools.ci', 'scope/workflow-path-filters.json'),
	repoPaths.rel('tools.lib', 'quality/literal-ratchet.cjs'),
	repoPaths.rel('tools.lib', 'quality/ledger.cjs'),
	repoPaths.rel('tools.lib', 'path_pattern.cjs'),
	// The Lua shards, the shared job slots, the base runs and their evidence.
	repoPaths.rel('tools.test', 'lib/carried-evidence.cjs'),
	repoPaths.rel('tools.test', 'lib/change-baseline.cjs'),
	repoPaths.rel('tools.test', 'lib/check-outputs.cjs'),
	repoPaths.rel('tools.test', 'lib/gate-failures.cjs'),
	repoPaths.rel('tools.test', 'lib/file-naming.cjs'),
	repoPaths.rel('tools.test', 'lib/driver-test-readers.cjs'),
	repoPaths.rel('tools.test', 'lib/diff-text.cjs'),
	repoPaths.rel('tools.test', 'lib/gate-evidence.cjs'),
	repoPaths.rel('tools.test', 'lib/static-gates.cjs'),
	repoPaths.rel('tools.test', 'lib/job-slots.cjs'),
	repoPaths.rel('tools.test', 'lib/lua-shards.cjs'),
	repoPaths.rel('tools.test', 'lib/unit-durations.cjs'),
	repoPaths.rel('tools.test', 'run-linux-lua.cjs'),
	repoPaths.rel('tools.test', 'lib/gate-interruption.cjs'),
	repoPaths.rel('tools.test', 'lib/source-bound-gates.cjs'),
	repoPaths.rel('tools.test', 'lib/wine-gate.cjs'),
	repoPaths.rel('tools.test', 'lib/nearest-ahk-tests.cjs'),
	repoPaths.rel('tools.test', 'lib/manifest-change.cjs'),
	repoPaths.rel('tools.test', 'lib/wine-host.cjs'),
	repoPaths.rel('tools.test', 'lib/wine-kernel32.cjs'),
	repoPaths.rel('tools.test', 'lib/pe-export-forwards.cjs'),
	repoPaths.rel('tools.test', 'lib/ahk-wine-ledger.cjs'),
	// The CI change impact planner owns the file-to-lane rule verify-change uses,
	// and plans each lane's Unit scope.
	repoPaths.rel('tools.ci', 'scope/change-impact.cjs'),
	repoPaths.rel('tools.ci', 'scope/manifest-names.cjs'),
	repoPaths.rel('tools.ci', 'scope/complete-only.cjs'),
	repoPaths.rel('tools.ci', 'scope/unit-scope.cjs'),
	repoPaths.rel('tools.ci', 'scope/impact-classes.cjs'),
	repoPaths.rel('tools.lib', 'paths.cjs'),
	repoPaths.rel('tools.lib', 'path-literals/names.cjs'),
	repoPaths.rel('tools.lib', 'path-literals/spelled.cjs'),
	repoPaths.rel('tools.lib', 'host/merge-bases.cjs'),
	repoPaths.rel('tools.ci', 'verdicts/job-ledger.cjs'),
	repoPaths.rel('tools.ci', 'scope/part-plan.cjs'),
	repoPaths.rel('tools.ci', 'scope/run-level.cjs'),
	repoPaths.rel('tools.ci', 'scope/script-requires.cjs'),
	repoPaths.rel('tools.ci', 'scope/quoted-reads.cjs'),
	repoPaths.rel('tools.ci', 'scope/branch-run.cjs'),
	repoPaths.rel('tools.ci', 'scope/common-scope.cjs'),
	repoPaths.rel('tools.ci', 'scope/common-lots.cjs'),
	repoPaths.rel('tools.ci', 'scope/plan-summary.cjs'),
	repoPaths.rel('tools.ci', 'scope/js-feature-matrix.cjs'),
	// The closed commit scope list, which verify-change checks over a pushed range.
	repoPaths.rel('tools.lib', 'modules/commit-scopes.cjs'),
	// The mount edit check of a pushed range, and the mounts it reads.
	repoPaths.rel('tools.lint', 'check-mount-edits.cjs'),
	repoPaths.rel('tools.build', 'mounts/build-module-mounts.cjs'),
	repoPaths.rel('tools.build', 'mounts/build-module-roots.cjs'),
	repoPaths.rel('tools.lib', 'modules/modules.cjs'),
	repoPaths.rel('tools.lib', 'modules/module-structure.cjs'),
	repoPaths.rel('tools.lib', 'host/git-paths.cjs')
]);

/**
 * Creates, empty, every feature-root folder of the checkout in a scratch tree.
 * @param {string} scratch Scratch checkout root.
 */
function seedFeatureFolders(scratch) {
	for (const root of FEATURE_ROOTS) {
		const source = path.join(repoPaths.REPO_ROOT, APP_ROOT, root);
		for (const entry of fs.readdirSync(source, { withFileTypes: true }))
			if (entry.isDirectory())
				fs.mkdirSync(path.join(scratch, APP_ROOT, root, entry.name), { recursive: true });
	}
}

module.exports = { PLANNER_DEPENDENCIES, seedFeatureFolders };
