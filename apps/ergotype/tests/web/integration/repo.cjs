// apps/ergotype/tests/web/integration/repo.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Test Repository Resolver
 * DESCRIPTION:
 * The repository's path resolver (manifest/paths.json) for the tests this
 * module holds. The module has its own package.json, so `#paths` does not
 * resolve from here: a marker walk finds the repository root, and a require
 * anchored at the root package.json reads its `#paths` import, the same
 * resolver every repository tool uses. A folder move then needs no edit here.
 *
 * FEATURES & RATIONALE:
 * 1. One resolver: the integration and browser tests read every path through
 *    it, never through a relative climb to the tools.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

const MANIFEST_REL = 'manifest/paths.json';

/**
 * Walks up from this file to the first folder holding the paths manifest.
 * @returns {string} Absolute repository root.
 */
function findRepoRoot() {
	let dir = __dirname;
	for (;;) {
		if (fs.existsSync(path.join(dir, MANIFEST_REL))) return dir;
		const parent = path.dirname(dir);
		if (parent === dir) throw new Error(`No ${MANIFEST_REL} above ${__dirname}.`);
		dir = parent;
	}
}

/** `{ REPO_ROOT, rel, abs, expand, ids }` of the repository `#paths` resolver. */
const repoPaths = createRequire(path.join(findRepoRoot(), 'package.json'))('#paths');

/**
 * Resolves a path inside the drivers' shared tree.
 * @param {...string} segments Path segments under the shared tree.
 * @returns {string} Absolute filesystem path.
 */
function shared(...segments) {
	return repoPaths.abs('ergoptia.shared', ...segments);
}

module.exports = { repoPaths, REPO_ROOT: repoPaths.REPO_ROOT, shared };
