// apps/ergoptia/src/node/repository.cjs

/**
 * ==============================================================================
 * MODULE: Root Imports of the Application
 * DESCRIPTION:
 * Reads what the root package.json names in its `imports`, for the build scripts of
 * the phones. The application has its own package.json, which hides the root's one
 * from its files, and an import may not leave the package that declares it.
 *
 * FEATURES & RATIONALE:
 * 1. No installed package: a phone build runs before `npm ci`.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

/** A file every checkout holds: walking up to it finds the root at any depth. */
const MARKER = path.join('manifest', 'paths.json');

/**
 * The repository root.
 * @returns {string}
 * @throws {Error} When no parent folder holds the marker.
 */
function repositoryRoot() {
	let directory = __dirname;
	while (!fs.existsSync(path.join(directory, MARKER))) {
		const parent = path.dirname(directory);
		if (parent === directory) throw new Error(`no repository above ${__dirname}`);
		directory = parent;
	}
	return directory;
}

module.exports = createRequire(path.join(repositoryRoot(), 'package.json'));
