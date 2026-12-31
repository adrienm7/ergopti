// tools/test/tools-codegen/helpers/script-tree-apps.cjs

/**
 * ==============================================================================
 * MODULE: Generator Sandbox (group 4 behavioural tests)
 * DESCRIPTION:
 * Most generators write into the repository when run, so each test runs a copy
 * of the script inside a temporary tree holding only what it reads. The tree
 * keeps the repository's layout, so the copied path resolvers find their marker
 * there and every write lands in the temporary folder.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { plantPaths } = require('../../lib/planted-paths.cjs');

const REPO = require('#paths').REPO_ROOT;

/**
 * Builds a temporary tree.
 * @param {object} options
 * @param {string[]} [options.copy] Repository-relative files or folders copied as they are.
 * @param {Object<string, string|Buffer>} [options.files] Fixture contents by relative path.
 * @returns {object} The tree, with read/write/run/list/remove.
 */
function sandbox({ copy = [], files = {} } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'g4-codegen-'));
	const at = (rel) => path.join(root, rel);
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
		fs.writeFileSync(at(rel), content);
	};
	plantPaths(root);
	for (const rel of copy) {
		fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
		fs.cpSync(path.join(REPO, rel), at(rel), { recursive: true });
	}
	for (const [rel, content] of Object.entries(files)) write(rel, content);
	// Third-party modules are read, never written, so a link is enough.
	fs.symlinkSync(path.join(REPO, 'node_modules'), at('node_modules'), 'dir');
	return {
		root,
		path: at,
		write,
		exists: (rel) => fs.existsSync(at(rel)),
		read: (rel) => fs.readFileSync(at(rel), 'utf8'),
		bytes: (rel) => fs.readFileSync(at(rel)),
		run: (script, args = []) =>
			spawnSync(process.execPath, [at(script), ...args], {
				cwd: root,
				encoding: 'utf8',
				timeout: 120000
			}),
		remove: () => fs.rmSync(root, { recursive: true, force: true })
	};
}

/**
 * Runs a callback on a fresh tree and removes the tree whatever happens.
 * @param {object} options sandbox() options.
 * @param {(box: object) => any} body The test body.
 * @returns {any} The body's result, awaited when it is a promise.
 */
function withSandbox(options, body) {
	const box = sandbox(options);
	let result;
	try {
		result = body(box);
	} catch (error) {
		box.remove();
		throw error;
	}
	if (result && typeof result.then === 'function') return result.finally(() => box.remove());
	box.remove();
	return result;
}

module.exports = { REPO, sandbox, withSandbox };
