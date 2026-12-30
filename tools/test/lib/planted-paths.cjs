// tools/test/lib/planted-paths.cjs

/**
 * ==============================================================================
 * MODULE: Planted Path Readers
 * DESCRIPTION:
 * A program copied into a temporary checkout reads its folders from the paths
 * manifest: this plants the manifest, its readers in every language and the
 * imports that name them, as they stand here.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const MANIFESTS = path.posix.dirname(repoPaths.MANIFEST_REL);

/** What a program needs to know its folders, relative to the root. */
const PATH_FILES = Object.freeze([
	repoPaths.MANIFEST_REL,
	`${MANIFESTS}/products.json`,
	`${MANIFESTS}/_generated/paths.env`,
	`${MANIFESTS}/_generated/paths.lua`,
	repoPaths.rel('tools.lib', 'repo-paths.cjs'),
	repoPaths.rel('tools.lib', 'product/products.cjs'),
	repoPaths.rel('tools.lib', 'RepoPaths.psm1'),
	repoPaths.rel('tools.lib', '_generated/paths.env'),
	repoPaths.rel('tools.lib', '_generated/repo_paths.py')
]);

/**
 * Plants the readers of the paths in a checkout. A package.json that is already
 * there keeps its fields and gains the imports.
 * @param {string} root The root of the checkout.
 */
function plantPaths(root) {
	for (const rel of PATH_FILES) {
		const to = path.join(root, rel);
		fs.mkdirSync(path.dirname(to), { recursive: true });
		fs.copyFileSync(path.join(repoPaths.REPO_ROOT, rel), to);
	}
	const file = path.join(root, 'package.json');
	const manifest = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
	const { imports } = require(path.join(repoPaths.REPO_ROOT, 'package.json'));
	const readers = { '#paths': imports['#paths'], '#products': imports['#products'] };
	manifest.imports = { ...manifest.imports, ...readers };
	fs.writeFileSync(file, `${JSON.stringify(manifest, null, '\t')}\n`);
}

/**
 * The names a source may read its paths by, for a function taken out of its file
 * and run alone.
 */
const PATH_READERS = Object.freeze({
	repoPaths,
	repoPath: repoPaths.expand,
	repoAbs: repoPaths.abs
});

/** Whether a script asks for the reader of the paths by this name. */
const isPathReader = (name) => name === '#paths' || /\/repo-paths\.cjs$/.test(name);

/**
 * The reader for a script whose modules are stand-ins: the true ids, in the
 * root the stand-in names. What a test replaces, it keeps.
 * @param {object} [stub] The members a test replaces.
 * @returns {object}
 */
function readerFor(stub = {}) {
	const root = stub.REPO_ROOT ?? repoPaths.REPO_ROOT;
	const rel = stub.rel ?? repoPaths.rel;
	const abs = (id, ...below) => path.join(root, rel(id), ...below);
	const expand = (text) => text.replace(/\{([\w.]+)\}/g, (_, id) => rel(id));
	return { ...repoPaths, REPO_ROOT: root, abs, expand, ...stub };
}

module.exports = { PATH_FILES, PATH_READERS, isPathReader, plantPaths, readerFor };
