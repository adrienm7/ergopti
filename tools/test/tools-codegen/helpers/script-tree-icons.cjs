// tools/test/tools-codegen/helpers/script-tree-icons.cjs

/**
 * ==============================================================================
 * MODULE: Disposable Repository Sandbox
 * DESCRIPTION:
 * Builds a throwaway tree under os.tmpdir() holding a copy of one tool, the
 * libraries it requires and fixture inputs, so a generator that writes where it
 * is installed can be run without touching the working copy.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const REPO = require('#paths').REPO_ROOT;

/** What every tool needs to locate its repository and name the products. */
const BASE_FILES = [
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	`${repoPath('{tools.lib}')}/paths.cjs`,
	`${repoPath('{tools.lib}')}/product/products.cjs`,
	'manifest/paths.json',
	'manifest/products.json'
];

/**
 * Creates a sandbox removed when the current test or suite ends.
 * @param {(cleanup: () => void) => void} onEnd node:test `after` or `t.after`.
 * @param {string[]} files Repository files to copy, besides the base ones.
 * @returns {object} Sandbox helpers rooted at the temporary tree.
 */
function sandbox(onEnd, files = []) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'g8-codegen-')));
	onEnd(() => fs.rmSync(root, { recursive: true, force: true }));
	const abs = (rel) => path.join(root, rel);
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(abs(rel)), { recursive: true });
		fs.writeFileSync(abs(rel), content);
	};
	const copy = (rel) => write(rel, fs.readFileSync(path.join(REPO, rel)));
	for (const rel of [...BASE_FILES, ...files]) copy(rel);
	// One link per package, so a cache a tool writes under node_modules/.cache
	// lands in the sandbox and not in the working copy.
	fs.mkdirSync(abs('node_modules'));
	for (const name of fs.readdirSync(path.join(REPO, 'node_modules')))
		if (name !== '.cache')
			fs.symlinkSync(path.join(REPO, 'node_modules', name), abs(`node_modules/${name}`));
	return {
		root,
		abs,
		write,
		copy,
		exists: (rel) => fs.existsSync(abs(rel)),
		read: (rel) => fs.readFileSync(abs(rel), 'utf8'),
		/** Runs a sandboxed script and returns its exit status and streams. */
		run: (script, args = [], env = {}) =>
			spawnSync(process.execPath, [abs(script), ...args], {
				cwd: root,
				env: { ...process.env, ...env },
				encoding: 'utf8'
			})
	};
}

module.exports = { REPO, sandbox };
