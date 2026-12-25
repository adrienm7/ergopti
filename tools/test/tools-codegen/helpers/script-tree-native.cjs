// tools/test/tools-codegen/helpers/script-tree-native.cjs

/**
 * ==============================================================================
 * MODULE: Disposable Repository Tree For Generator Tests
 * DESCRIPTION:
 * Most generators write into the repository as soon as they run. The g6 tests
 * therefore run a copy of each script inside an os.tmpdir() tree that holds the
 * path manifests, {tools.lib} and only the fixtures the test declares, so a run
 * can never touch a committed file and a missing fixture fails loudly.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const REPO = require('#paths').REPO_ROOT;

/**
 * Creates the tree and removes it when the test context ends.
 * @param {import('node:test').TestContext} t Owning test.
 * @param {string[]} copies Repository paths (files or folders) copied verbatim.
 * @returns {{root: string, write: Function, read: Function, exists: Function, list: Function, run: Function}}
 */
function makeTree(t, copies) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'g6-tree-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const rel of ['package.json', 'manifest', repoPath('{tools.lib}'), ...copies])
		fs.cpSync(path.join(REPO, rel), path.join(root, rel), { recursive: true });
	fs.symlinkSync(path.join(REPO, 'node_modules'), path.join(root, 'node_modules'), 'dir');
	const at = (rel) => path.join(root, rel);
	return {
		root,
		write(rel, data) {
			fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
			fs.writeFileSync(at(rel), data);
		},
		read: (rel) => fs.readFileSync(at(rel), 'utf8'),
		exists: (rel) => fs.existsSync(at(rel)),
		list: (rel) => fs.readdirSync(at(rel)).sort(),
		run: (script, args = []) =>
			spawnSync(process.execPath, [at(script), ...args], { cwd: root, encoding: 'utf8' })
	};
}

module.exports = { REPO, makeTree };
