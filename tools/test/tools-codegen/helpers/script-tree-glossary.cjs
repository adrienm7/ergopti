// tools/test/tools-codegen/helpers/script-tree-glossary.cjs

/**
 * ==============================================================================
 * MODULE: Throwaway Repository Tree (group 2 tests)
 * DESCRIPTION:
 * Builds a temporary repository holding a COPY of the scripts under test and of
 * the {tools.lib} modules, with fixture data around them. The generators resolve
 * their inputs and outputs from their own location, so a copy reads the fixtures
 * and writes inside the temporary folder, never in the checkout.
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
 * Creates the tree.
 * @param {string[]} scripts Repository-relative files to copy verbatim.
 * @returns {object} Helpers bound to the tree.
 */
function makeTree(scripts) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'g2-tree-'));
	const abs = (rel) => path.join(root, rel);
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(abs(rel)), { recursive: true });
		fs.writeFileSync(
			abs(rel),
			typeof content === 'string' ? content : JSON.stringify(content, null, '\t')
		);
	};
	const copy = (rel) => {
		fs.mkdirSync(path.dirname(abs(rel)), { recursive: true });
		fs.cpSync(path.join(REPO, rel), abs(rel), { recursive: true });
	};
	for (const rel of [
		repoPath('{tools.lib}'),
		'manifest/paths.json',
		'manifest/products.json',
		'package.json'
	])
		copy(rel);
	for (const rel of scripts) copy(rel);
	fs.symlinkSync(path.join(REPO, 'node_modules'), abs('node_modules'), 'dir');
	return {
		root,
		abs,
		write,
		copy,
		read: (rel) => fs.readFileSync(abs(rel), 'utf8'),
		exists: (rel) => fs.existsSync(abs(rel)),
		require: (rel) => require(abs(rel)),
		run: (rel, args = []) =>
			spawnSync(process.execPath, [abs(rel), ...args], { cwd: root, encoding: 'utf8' }),
		remove: () => fs.rmSync(root, { recursive: true, force: true })
	};
}

module.exports = { makeTree, REPO };
