// tools/test/tools-codegen/helpers/script-tree-lua.cjs

/**
 * ==============================================================================
 * MODULE: Generator Sandbox (group 5)
 * DESCRIPTION:
 * Several generators write into the repository from fixed paths. This helper
 * builds a throwaway tree holding the generator, the tool libraries and the path
 * manifests, so a test feeds it fixtures and reads what it wrote without ever
 * touching a committed file. It also runs generated Lua in a real interpreter.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const REPO = require('#paths').REPO_ROOT;
const SHARED = path.join(REPO, repoPath('{ergoptia.shared}'));

// ===================================
// ===================================
// ======= 1/ Throwaway tree =========
// ===================================
// ===================================

/**
 * Creates a tree the generators treat as a repository; removed after the test.
 * @param {object} t node:test context.
 * @param {string[]} scripts File names under {tools.codegen} to copy.
 * @param {Object<string,string|Buffer>} [files] Fixtures by repository-relative path.
 * @returns {object} Accessors for the tree.
 */
function sandbox(t, scripts, files = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'g5-codegen-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const abs = (rel) => path.join(root, rel);
	const write = (rel, body) => {
		fs.mkdirSync(path.dirname(abs(rel)), { recursive: true });
		fs.writeFileSync(abs(rel), body);
	};
	fs.cpSync(path.join(REPO, repoPath('{tools.lib}')), abs(repoPath('{tools.lib}')), {
		recursive: true
	});
	for (const script of scripts)
		write(
			`${repoPath('{tools}')}/codegen/${script}`,
			fs.readFileSync(path.join(REPO, repoPath('{tools.codegen}'), script))
		);
	for (const name of ['paths.json', 'products.json'])
		write(`manifest/${name}`, fs.readFileSync(path.join(REPO, 'manifest', name)));
	fs.symlinkSync(path.join(REPO, 'node_modules'), abs('node_modules'), 'dir');
	for (const [rel, body] of Object.entries(files)) write(rel, body);
	return {
		root,
		abs,
		write,
		exists: (rel) => fs.existsSync(abs(rel)),
		read: (rel) => fs.readFileSync(abs(rel), 'utf8'),
		require: (script) => require(abs(`${repoPath('{tools}')}/codegen/${script}`)),
		run: (script, ...args) =>
			spawnSync(process.execPath, [abs(`${repoPath('{tools}')}/codegen/${script}`), ...args], {
				cwd: root,
				encoding: 'utf8'
			})
	};
}

// ===================================
// ===================================
// ======= 2/ Lua execution ==========
// ===================================
// ===================================

/**
 * Loads a generated Lua module as `M` and runs a probe against it. The shared
 * engine modules it requires are the committed ones, read only.
 * @param {object} t node:test context.
 * @param {string} moduleSource Generated Lua.
 * @param {string} probe Lua statements; what they print is returned.
 * @param {string} [interpreter] "luajit" or "lua5.4".
 * @returns {string} Standard output.
 */
function runLua(t, moduleSource, probe, interpreter = 'luajit') {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'g5-lua-'));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	fs.writeFileSync(path.join(dir, 'generated.lua'), moduleSource);
	fs.writeFileSync(
		path.join(dir, 'probe.lua'),
		`package.path = ${JSON.stringify(`${SHARED}/?.lua;${SHARED}/?/init.lua;`)} .. package.path\n` +
			`local M = dofile(${JSON.stringify(path.join(dir, 'generated.lua'))})\n${probe}\n`
	);
	const result = spawnSync(interpreter, [path.join(dir, 'probe.lua')], {
		cwd: dir,
		encoding: 'utf8'
	});
	if (result.status !== 0)
		throw new Error(`${interpreter} failed: ${result.error || result.stderr}`);
	return result.stdout;
}

module.exports = { REPO, sandbox, runLua };
