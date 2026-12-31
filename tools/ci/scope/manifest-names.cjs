// tools/ci/scope/manifest-names.cjs

/**
 * ==============================================================================
 * MODULE: Manifest Names
 * DESCRIPTION:
 * The ids the path manifest gives a repository path, and the generated files that
 * spell every path of it, for the planner's search of who reads a changed file.
 *
 * FEATURES & RATIONALE:
 * 1. A projection names each path without reading it: counted as a reader, it would
 *    select every lane for every change.
 * 2. The projections depend on the checkout alone, so one process searches them once.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const { REPO_ROOT, manifest, rel } = require('#paths');

const MAX_OUTPUT = 1 << 28;

/**
 * The manifest anchor ids of each repository path. A driver reads a
 * folder through its id (repo_paths.dir('docs.memory')) as well as its path.
 * @returns {Map<string, string[]>} Path to ids.
 */
function idsByPath() {
	const byPath = new Map();
	// A bare root id (site, docs, tools) is a common word, not a read of the folder.
	for (const id of Object.keys(manifest.anchors)) {
		const target = rel(id);
		if (!byPath.has(target)) byPath.set(target, []);
		byPath.get(target).push(id);
	}
	return byPath;
}

const projections = new Map();

/**
 * The generated projections of the manifest, which spell every path without reading it.
 * @param {string[]} roots The folders searched.
 * @returns {string[]} Their repository paths.
 */
function manifestProjections(roots) {
	const key = roots.join('\0');
	if (!projections.has(key)) projections.set(key, searchProjections(roots));
	return projections.get(key);
}

/** The search of manifestProjections, which reads the checkout alone. */
function searchProjections(roots) {
	try {
		return execFileSync(
			'git',
			['grep', '-l', '-F', 'AUTO-GENERATED from manifest/paths.json', '--', ...roots],
			{ cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: MAX_OUTPUT, stdio: ['ignore', 'pipe', 'pipe'] }
		)
			.split('\n')
			.filter((line) => line !== '');
	} catch (error) {
		if (error.status === 1) return [];
		throw error;
	}
}

module.exports = { idsByPath, manifestProjections };
