// .github/actions/repo-paths/index.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths Action
 * DESCRIPTION:
 * Appends the lines of the CI paths environment to the job's environment file.
 * It finds the repository by walking up to the paths manifest and reaches the
 * tools through the root package.json, so it spells no folder itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

/** The manifest's own place, the one path a reader has to know. */
const MANIFEST = path.join('manifest', 'paths.json');

let root = __dirname;
while (!fs.existsSync(path.join(root, MANIFEST))) {
	const parent = path.dirname(root);
	if (parent === root) throw new Error(`no ${MANIFEST} above ${__dirname}`);
	root = parent;
}
const paths = createRequire(path.join(root, 'package.json'))('#paths');
const products = createRequire(path.join(root, 'package.json'))('#products');
const { environmentLines } = require(paths.abs('tools.ci', 'runner/paths-env.cjs'));

if (!process.env.GITHUB_ENV) throw new Error('GITHUB_ENV is not set: this runs as a step of a job');
fs.appendFileSync(process.env.GITHUB_ENV, environmentLines(paths.ids, products.manifest));
