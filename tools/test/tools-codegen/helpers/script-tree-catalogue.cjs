// tools/test/tools-codegen/helpers/script-tree-catalogue.cjs

/**
 * ==============================================================================
 * MODULE: Throwaway Repository Tree
 * DESCRIPTION:
 * Builds, under os.tmpdir(), the few files one generator needs, so its command
 * line can run without ever writing into the repository. The generators find
 * their root by walking up to manifest/paths.json, so a copied script reads and
 * writes only inside the copy.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = require('#paths').REPO_ROOT;

// Every tree needs the path and product manifests and the helpers that read them.
// Found by resolution rather than under ROOT: a mutation sandbox is a partial copy
// of the repository, whose dependencies sit in a folder above it.
const TOML_ENTRY = require.resolve('smol-toml');
const MODULES = TOML_ENTRY.slice(0, TOML_ENTRY.lastIndexOf(`${path.sep}smol-toml${path.sep}`));

const BASE = [
	'package.json',
	'manifest/paths.json',
	'manifest/products.json',
	repoPath('{tools.lib}')
];

/**
 * Creates one tree and registers its removal on the test context.
 * @param {{after: Function}} t node:test context.
 * @param {{copy?: string[], files?: Record<string, string>}} spec Repository paths
 *   to copy, then fixture files to write over them.
 * @returns {{dir: string, path: Function, read: Function, write: Function, exists: Function, run: Function}}
 */
function makeTree(t, { copy = [], files = {} } = {}) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-g3-'));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	const abs = (relative) => path.join(dir, relative);
	const write = (relative, content) => {
		fs.mkdirSync(path.dirname(abs(relative)), { recursive: true });
		fs.writeFileSync(abs(relative), content, 'utf8');
	};
	for (const relative of [...BASE, ...copy]) {
		fs.mkdirSync(path.dirname(abs(relative)), { recursive: true });
		fs.cpSync(path.join(ROOT, relative), abs(relative), { recursive: true });
	}
	fs.symlinkSync(MODULES, abs('node_modules'), 'dir');
	for (const [relative, content] of Object.entries(files)) write(relative, content);
	return {
		dir,
		path: abs,
		write,
		read: (relative) => fs.readFileSync(abs(relative), 'utf8'),
		exists: (relative) => fs.existsSync(abs(relative)),
		run: (script, args = [], env = {}) =>
			spawnSync(process.execPath, [abs(script), ...args], {
				cwd: dir,
				encoding: 'utf8',
				env: { ...process.env, ...env }
			})
	};
}

module.exports = { ROOT, makeTree };
