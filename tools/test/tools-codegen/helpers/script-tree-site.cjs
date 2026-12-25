// tools/test/tools-codegen/helpers/script-tree-site.cjs

/**
 * ==============================================================================
 * MODULE: Temporary Repository Tree
 * DESCRIPTION:
 * Builds a throwaway repository under os.tmpdir() holding a copy of one
 * generator, the real path libraries it needs and fixture sources, so a
 * generator that writes on load can run without touching the checkout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const REPO = require('#paths').REPO_ROOT;

// ====================================
// ====================================
// ======= 1/ Tree Construction =======
// ====================================
// ====================================

/**
 * Creates a tree and removes it when the test ends.
 * @param {import('node:test').TestContext} t The test.
 * @param {string[]} copies Repository files copied unchanged (the code under test).
 * @param {Record<string, string|object>} [files] Fixtures: text as is, objects as JSON.
 * @returns {object} The tree handle.
 */
function makeTree(t, copies, files = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'g7-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const at = (rel) => path.join(root, rel);
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
		fs.writeFileSync(at(rel), typeof content === 'string' ? content : JSON.stringify(content));
	};
	for (const rel of ['manifest/paths.json', ...copies]) {
		fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
		fs.copyFileSync(path.join(REPO, rel), at(rel));
	}
	for (const [rel, content] of Object.entries(files)) write(rel, content);
	// Third-party packages (smol-toml, sharp) resolve from the checkout.
	fs.symlinkSync(path.join(REPO, 'node_modules'), at('node_modules'), 'dir');

	const run = (rel, args = []) =>
		spawnSync(process.execPath, [at(rel), ...args], { cwd: root, encoding: 'utf8' });
	return {
		root,
		at,
		write,
		run,
		ok(rel, args) {
			const result = run(rel, args);
			assert.equal(result.status, 0, result.stderr);
			return result;
		},
		refuses(rel, pattern, args) {
			const result = run(rel, args);
			assert.notEqual(result.status, 0, 'the generator accepted a refused input');
			assert.match(result.stderr, pattern);
			return result;
		},
		read: (rel) => fs.readFileSync(at(rel), 'utf8'),
		exists: (rel) => fs.existsSync(at(rel))
	};
}

// =================================
// =================================
// ======= 2/ Lua Evaluation =======
// =================================
// =================================

/**
 * Loads a generated Lua table with LuaJIT and returns it as JSON, so a test
 * reads what a driver would read rather than the spelling of the file.
 * @param {string} file Absolute path of a module returning a table.
 * @returns {any} The value (Lua sequences become arrays).
 */
function loadLua(file) {
	const script = `
local function quote(s)
	return '"' .. s:gsub('[%c"\\\\]', function(c) return string.format('\\\\u%04x', c:byte()) end) .. '"'
end
local function json(v)
	if type(v) == "string" then return quote(v) end
	if type(v) ~= "table" then return tostring(v) end
	local out = {}
	if #v > 0 then
		for i = 1, #v do out[i] = json(v[i]) end
		return "[" .. table.concat(out, ",") .. "]"
	end
	for k, x in pairs(v) do out[#out + 1] = quote(tostring(k)) .. ":" .. json(x) end
	return "{" .. table.concat(out, ",") .. "}"
end
io.write(json(dofile(arg[1])))`;
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'g7-lua-'));
	try {
		const reader = path.join(dir, 'read.lua');
		fs.writeFileSync(reader, script);
		const result = spawnSync('luajit', [reader, file], { encoding: 'utf8' });
		assert.equal(result.status, 0, result.stderr);
		return JSON.parse(result.stdout);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

module.exports = { REPO, makeTree, loadLua };
