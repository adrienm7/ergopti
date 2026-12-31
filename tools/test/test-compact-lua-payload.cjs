// tools/test/test-compact-lua-payload.cjs

/**
 * ==============================================================================
 * MODULE: Lua Payload Compactor Guard
 * DESCRIPTION:
 * Proves that compact-lua-payload.cjs changes no program: every Lua
 * module the macOS and Linux packages ship compiles to the same chunk before and
 * after, debug lines included, and the traps of the Lua lexer are read as Lua
 * reads them.
 *
 * REPO_ROOT CAUSE ENCODED:
 * A comment stripper that mistakes `"--"` or `[[--]]` for a comment corrupts a
 * pattern silently, and one that drops lines makes every field report name the
 * wrong line. Lua 5.4 compiles both texts: its chunks are reproducible, which
 * LuaJIT's are not.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { compactLua, compactTree } = require('../build/release/compact-lua-payload.cjs');

const LUA = 'lua5.4';

// ======================================
// ======= 1/ The lexer's traps =========
// ======================================

const CASES = [
	['local a = 1 -- note\nlocal b', 'local a = 1\nlocal b'],
	['\t\tif x then\n\t\t\ty()\n\t\tend\n', 'if x then\ny()\nend\n'],
	['--- doc\n--- more\nreturn 1', '\n\nreturn 1'],
	['--[[ one\ntwo ]] return 2', '\nreturn 2'],
	['a --[==[ ]] ]==] b', 'a b'],
	['--[=[ x\ny ]=]\nz', '\n\nz'],
	['p = "%-%- [[" -- c', 'p = "%-%- [["'],
	["q = 'it\\'s -- not a comment'", "q = 'it\\'s -- not a comment'"],
	['r = [[ -- kept\n\t\tkept ]]', 'r = [[ -- kept\n\t\tkept ]]'],
	['s = [==[ ]] -- ]==] .. t[1]', 's = [==[ ]] -- ]==] .. t[1]'],
	['u = a - -b', 'u = a - -b'],
	['v = t[i[1]] --[ line, not block\nw()', 'v = t[i[1]]\nw()'],
	['x = "a\\\n  -- b"', 'x = "a\\\n  -- b"'],
	['#!/usr/bin/env lua -- x\ny()', '#!/usr/bin/env lua -- x\ny()'],
	['-- Copyright (c) 2020 Someone\nz()', '-- Copyright (c) 2020 Someone\nz()']
];
for (const [source, expected] of CASES)
	assert.equal(compactLua(source), expected, JSON.stringify(source));
for (const broken of ['a = "open\n', 'b = [[ open', '--[[ open', "c = 'open"])
	assert.throws(() => compactLua(broken), /unterminated Lua string or comment at line 1/);

// ======================================
// ======= 2/ Every shipped module ======
// ======================================

const COMPARE = `
local before, after = arg[1], arg[2]
local count = 0
local function chunk(root, name)
	local handle = assert(io.open(root .. "/" .. name, "rb"))
	local text = handle:read("a"):gsub("^#[^\\n]*", "")
	handle:close()
	return string.dump(assert(load(text, "@" .. name, "t")))
end
for name in io.lines() do
	count = count + 1
	if chunk(before, name) ~= chunk(after, name) then error(name .. " compiles to another chunk") end
end
print(count)
`;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-compact-lua-'));
try {
	const before = path.join(scratch, 'before');
	const after = path.join(scratch, 'after');
	const trees = ['ergoptia.linux', 'ergoptia.macos', 'ergoptia.shared'].map((id) =>
		repoPaths.rel(id)
	);
	const names = execFileSync('git', ['-C', REPO_ROOT, 'ls-files', '-z', '--', ...trees], {
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	})
		.split('\0')
		.filter((name) => name.endsWith('.lua') && !name.includes('/tests/'));
	assert.ok(names.length > 1000, `the scan found only ${names.length} Lua modules`);
	for (const name of names) {
		for (const root of [before, after]) {
			fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
			fs.copyFileSync(path.join(REPO_ROOT, name), path.join(root, name));
		}
	}
	const total = compactTree(after);
	assert.ok(total.after < total.before * 0.75, 'the comments did not leave the staged sources');
	const vendored = names.filter((name) => name.includes('/vendor/'));
	assert.ok(vendored.length > 0, 'the scan found no vendored module');
	for (const name of vendored)
		assert.deepEqual(
			fs.readFileSync(path.join(after, name)),
			fs.readFileSync(path.join(REPO_ROOT, name))
		);
	const script = path.join(scratch, 'compare.lua');
	fs.writeFileSync(script, COMPARE);
	const compared = spawnSync(LUA, [script, before, after], {
		input: names.join('\n') + '\n',
		encoding: 'utf8'
	});
	assert.equal(compared.status, 0, compared.stderr || compared.error?.message);
	assert.equal(Number(compared.stdout), names.length, 'every module must have been compared');
	console.log(
		`[OK] Lua payload compactor: ${names.length} modules compile to the same chunks, ` +
			`${total.before} -> ${total.after} bytes.`
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// The command line never edits the sources themselves.
const refused = spawnSync(
	process.execPath,
	[
		repoPaths.abs('tools.build', 'release/compact-lua-payload.cjs'),
		repoPaths.abs('ergoptia.linux')
	],
	{ encoding: 'utf8' }
);
assert.notEqual(refused.status, 0);
assert.match(refused.stderr, /Refusing to compact tracked sources/);
