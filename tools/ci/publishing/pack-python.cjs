// tools/ci/publishing/pack-python.cjs

/**
 * ==============================================================================
 * MODULE: Python Package Stager
 * DESCRIPTION:
 * Gathers the source tree of a module's Python distribution, which the « Publish
 * packages » workflow builds and the gate (test-package-python.cjs) installs: the
 * same files in both.
 *
 * FEATURES & RATIONALE:
 * 1. The module keeps its layout and Python gets its own: [tool.ergopti.files] of
 *    the pyproject.toml says which file each path of the package is.
 * 2. Nothing else travels: a file the table does not name stays in the repository,
 *    its scripts and their imports of repository tools included.
 *
 * USAGE: node pack-python.cjs <module folder> <empty output folder>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { REPO_ROOT, ids } = require('../../lib/repo-paths.cjs');
const { ownedFile } = require('./pack-package.cjs');

const PROJECT = 'pyproject.toml';

/**
 * Writes the source tree of a distribution.
 * @param {string} dir The module's folder.
 * @param {string} out The tree's folder, created when absent.
 * @returns {{name: string, version: string, files: string[]}} What was staged, sorted.
 * @throws {Error} When the project names no file, or the folder is not empty.
 */
function stagePython(dir, out) {
	const text = fs.readFileSync(path.join(dir, PROJECT), 'utf8');
	const { project, tool = {} } = toml.parse(text);
	const files = tool.ergopti && tool.ergopti.files;
	if (!files) throw new Error(`${dir}/${PROJECT} has no [tool.ergopti.files]`);
	fs.mkdirSync(out, { recursive: true });
	if (fs.readdirSync(out).length) throw new Error(`${out} is not empty`);
	const tree = { root: REPO_ROOT, places: ids };
	for (const [target, owned] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(out, target)), { recursive: true });
		fs.copyFileSync(ownedFile(dir, owned, tree), path.join(out, target));
	}
	fs.copyFileSync(path.join(REPO_ROOT, 'LICENSE'), path.join(out, 'LICENSE'));
	fs.writeFileSync(path.join(out, PROJECT), text);
	return {
		name: project.name,
		version: project.version,
		files: [...Object.keys(files), 'LICENSE', PROJECT].sort()
	};
}

if (require.main === module) {
	const [dir, out, ...rest] = process.argv.slice(2);
	if (!dir || !out || rest.length) {
		process.stderr.write('usage: pack-python.cjs <module folder> <empty output folder>\n');
		process.exit(2);
	}
	const { name, version } = stagePython(path.resolve(dir), path.resolve(out));
	process.stdout.write(`${name} ${version} staged in ${out}\n`);
}

module.exports = Object.freeze({ stagePython });
