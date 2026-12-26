// tools/test/mutation/tools/build/lib/build-file.cjs

/**
 * ==============================================================================
 * MODULE: Build Tool Finder
 * DESCRIPTION:
 * Finds a build tool by its name alone, in the folder of its subject below
 * {tools.build}. The search starts from this file, so a copy of the tree is tested.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../../../../lib/repo-paths.cjs');

const BUILD_DIR = repoPaths.abs('tools.build');
const folders = new Map();
for (const entry of fs.readdirSync(BUILD_DIR, { recursive: true, withFileTypes: true }))
	if (entry.isFile() && !folders.has(entry.name)) folders.set(entry.name, entry.parentPath);

/**
 * @param {string} name File name of a build tool.
 * @returns {string} Its absolute path.
 */
function buildFile(name) {
	if (!folders.has(name)) throw new Error(`No build tool is named ${name}.`);
	return path.join(folders.get(name), name);
}

module.exports = { BUILD_DIR, buildFile };
