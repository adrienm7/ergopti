// tools/test/tools-codegen/helpers/script-tree-theme.cjs

/**
 * ==============================================================================
 * MODULE: Generator Test Trees
 * DESCRIPTION:
 * Shared by the g9 generator tests: a throwaway repository under os.tmpdir()
 * holding copies of a generator and the fixtures it reads, so a generator that
 * writes on load never touches the real tree, and a LuaJIT runner that executes
 * generated Lua instead of reading its text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { plantPaths } = require('../../lib/planted-paths.cjs');

const REPO = require('#paths').REPO_ROOT;

/**
 * Builds a temp repository removed when the test ends.
 * @param {{after: (fn: () => void) => void}} t The running test.
 * @param {{copy?: string[], files?: Record<string, string|Buffer|object>}} spec Repository
 *   files to copy verbatim and fixtures to write (objects are written as JSON).
 * @returns {{root: string, read: (rel: string) => string, exists: (rel: string) => boolean,
 *   write: (rel: string, body: string|Buffer|object) => void,
 *   run: (rel: string, args?: string[]) => {status: number, stdout: string, stderr: string}}}
 */
function makeTree(t, { copy = [], files = {} } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'g9-gen-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (rel, body) => {
		const file = path.join(root, rel);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		const raw = typeof body === 'string' || Buffer.isBuffer(body);
		fs.writeFileSync(file, raw ? body : JSON.stringify(body));
	};
	plantPaths(root);
	for (const rel of copy) write(rel, fs.readFileSync(path.join(REPO, rel)));
	for (const [rel, body] of Object.entries(files)) write(rel, body);
	// Third-party parsers resolve from the copy as they do from the repository.
	fs.symlinkSync(path.join(REPO, 'node_modules'), path.join(root, 'node_modules'), 'dir');
	return {
		root,
		write,
		read: (rel) => fs.readFileSync(path.join(root, rel), 'utf8'),
		exists: (rel) => fs.existsSync(path.join(root, rel)),
		run: (rel, args = []) =>
			spawnSync(process.execPath, [path.join(root, rel), ...args], {
				cwd: root,
				encoding: 'utf8'
			})
	};
}

/**
 * Runs a chunk against a generated Lua module, loaded as the local M.
 * @param {string} moduleText The generated module.
 * @param {string} chunk Lua code printing what the test reads.
 * @returns {string[]} The printed lines.
 */
function runLua(moduleText, chunk) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'g9-lua-'));
	try {
		const file = path.join(dir, 'module.lua');
		fs.writeFileSync(file, moduleText);
		const main = path.join(dir, 'main.lua');
		fs.writeFileSync(main, `local M = dofile(${JSON.stringify(file)})\n${chunk}\n`);
		const run = spawnSync('luajit', [main], { encoding: 'utf8' });
		assert.equal(run.status, 0, run.stderr);
		return run.stdout.split('\n').slice(0, -1);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

/** Encodes a returned Lua table as JSON; an empty table reads as an empty list. */
const DUMP = `local function dump(v)
	if type(v) == "string" then
		return '"' .. v:gsub('[%c"\\\\]', function(c) return string.format("\\\\u%04x", c:byte()) end) .. '"'
	end
	if type(v) ~= "table" then return tostring(v) end
	local out = {}
	if #v > 0 or next(v) == nil then
		for i = 1, #v do out[i] = dump(v[i]) end
		return "[" .. table.concat(out, ",") .. "]"
	end
	for k, item in pairs(v) do out[#out + 1] = dump(tostring(k)) .. ":" .. dump(item) end
	return "{" .. table.concat(out, ",") .. "}"
end
print(dump(M))`;

/**
 * Loads a generated Lua data module as a JavaScript value.
 * @param {string} moduleText The generated module.
 * @returns {any} The value the module returns.
 */
function loadLua(moduleText) {
	return JSON.parse(runLua(moduleText, DUMP).join('\n'));
}

module.exports = { REPO, makeTree, runLua, loadLua };
