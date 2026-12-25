// tools/test/tools-codegen/helpers/script-tree.cjs

/**
 * ==============================================================================
 * MODULE: Disposable Generator Tree
 * DESCRIPTION:
 * Most generators write into their own repository when run. The tests of this
 * group copy a script, the path helpers it requires and fixture inputs into a
 * temporary tree, run the copy there and remove the tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

// Resolved from this file so a mutation sandbox copies its own instrumented scripts.
const REPO = require('#paths').REPO_ROOT;
const repoPaths = require('#paths');

// What {tools.lib}/paths.cjs and products.cjs need to load from a tree.
const PATH_HELPERS = [
	`${repoPath('{tools.lib}')}/paths.cjs`,
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	'manifest/paths.json',
	'package.json'
];

/**
 * Writes one file below a root, creating its folders.
 * @param {string} root Tree root.
 * @param {string} rel Repository-relative path.
 * @param {string|Buffer} content File content.
 */
function put(root, rel, content) {
	const file = path.join(root, rel);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, content);
}

/**
 * Builds a tree, hands it to a test body and removes it.
 * @param {{copy?: string[], files?: Object<string,string|Buffer>}} spec Repository
 *   files to copy and fixture files to write.
 * @param {function(string): void} body Receives the tree root.
 */
function withTree({ copy = [], files = {} }, body) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-g10-')));
	try {
		for (const rel of [...PATH_HELPERS, ...copy])
			put(root, rel, fs.readFileSync(path.join(REPO, rel)));
		for (const [rel, content] of Object.entries(files)) put(root, rel, content);
		body(root);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/**
 * Runs a Node script of the tree from the tree's root.
 * @param {string} root Tree root.
 * @param {string} rel Script path.
 * @param {string[]} [args] Arguments.
 * @param {{node?: string[], env?: object}} [options] Node flags and extra environment.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function runScript(root, rel, args = [], { node = [], env = {} } = {}) {
	return spawnSync(process.execPath, [...node, path.join(root, rel), ...args], {
		cwd: root,
		encoding: 'utf8',
		env: { ...process.env, ...env }
	});
}

/** Reads a file of a tree as text. */
const read = (root, rel) => fs.readFileSync(path.join(root, rel), 'utf8');

/**
 * Requiring a generator writes nothing; running it writes its output.
 * @param {string} root Temporary tree holding the script.
 * @param {string} script Repository-relative script.
 * @param {string} output Repository-relative file the run writes.
 * @returns {import('node:child_process').SpawnSyncReturns<string>} The run.
 */
function runAfterRequire(root, script, output) {
	put(root, 'load.cjs', `require('./${script}');\n`);
	assert.equal(runScript(root, 'load.cjs').status, 0);
	assert.ok(!fs.existsSync(path.join(root, output)));
	const run = runScript(root, script);
	assert.equal(run.status, 0, run.stderr);
	return run;
}

module.exports = { REPO, repoPaths, put, withTree, runScript, runAfterRequire, read };
