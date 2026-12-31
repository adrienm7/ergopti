// tools/test/test-module-roots.cjs

/**
 * ==============================================================================
 * MODULE: Module Roots Gate
 * DESCRIPTION:
 * The Lua drivers will read mounted modules from their packages through
 * core/lifecycle/engine/module_roots.lua and its generated table
 * (restructure-final.md section 3.1), and the copies will then be deleted. A
 * wrong table entry would load another file under the right name, silently.
 * While the copies still exist they are the oracle: this gate runs the real
 * Lua resolver, under the host's Lua, on every mounted Lua file of the shared,
 * macOS and Linux trees and requires the exact source the mount copied, by
 * path and by dotted module name, and requires nothing for the files the app
 * tree owns. It also refuses a stale table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { mountFiles, mountList } = require('../build/mounts/build-module-mounts.cjs');
const { moduleRoots, render, OUTPUT, ROOTS } = require('../build/mounts/build-module-roots.cjs');

const ROOT = repoPaths.REPO_ROOT;

// Floors: a gate that compares nothing passes for free.
const MIN_MOUNTED = 900; // Mounted Lua files under the three roots (1,007 on 2026-12-27).
const MIN_OWNED = 500; // Lua files the app tree owns there.

const committed = fs.readFileSync(path.join(ROOT, OUTPUT), 'utf8');
assert.equal(
	committed,
	render(moduleRoots(mountList())),
	'the module roots table is stale: run npm run gen'
);

const bases = Object.entries(ROOTS).map(([key, id]) => ({ key, base: `${repoPaths.rel(id)}/` }));
const rootOf = (file) => bases.find((b) => file.startsWith(b.base));
const mounted = new Set();
const cases = [];
for (const { source, mount } of mountFiles()) {
	const root = rootOf(mount);
	if (!root || !mount.endsWith('.lua')) continue;
	mounted.add(mount);
	cases.push({ root: root.key, relative: mount.slice(root.base.length), expected: source });
}
const owned = gitPaths(ROOT, ['ls-files', '-z'])
	.filter((f) => f.endsWith('.lua') && rootOf(f) && !mounted.has(f))
	.map((f) => ({ root: rootOf(f).key, relative: f.slice(rootOf(f).base.length), expected: null }));
assert.ok(cases.length >= MIN_MOUNTED, `only ${cases.length} mounted Lua files`);
assert.ok(owned.length >= MIN_OWNED, `only ${owned.length} owned Lua files`);

// A module name: the dotted path, init.lua naming its folder.
const moduleName = (relative) => relative.replace(/(\/init)?\.lua$/, '').replaceAll('/', '.');
const lua = (s) => JSON.stringify(s);
const rows = [...cases, ...owned].map(
	(c) =>
		`{ root = ${lua(c.root)}, relative = ${lua(c.relative)}, name = ${lua(moduleName(c.relative))}, expected = ${c.expected ? lua(c.expected) : 'false'} },`
);
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'module-roots-'));
const casesFile = path.join(work, 'cases.lua');
fs.writeFileSync(casesFile, `return {\n${rows.join('\n')}\n}\n`);
const script = `
local repository, shared, cases_file = ...
package.path = shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path
local Roots = require("core.lifecycle.engine.module_roots")
local failures = {}
for _, c in ipairs(dofile(cases_file)) do
	local want = c.expected and (repository .. "/" .. c.expected) or nil
	local got = Roots.file(repository, c.root, c.relative)
	if got ~= want then
		failures[#failures + 1] = c.root .. ":" .. c.relative .. " -> " .. tostring(got) .. ", want " .. tostring(want)
	end
	if want then
		local by_name = Roots.module_file(repository, { c.root }, c.name)
		if by_name ~= want then
			failures[#failures + 1] = c.root .. ":" .. c.name .. " (name) -> " .. tostring(by_name)
		end
	end
end
for i = 1, math.min(#failures, 40) do io.stderr:write(failures[i], "\\n") end
os.exit(#failures == 0 and 0 or 1)
`;
const run = spawnSync('lua', ['-', ROOT, repoPaths.abs('ergoptia.shared'), casesFile], {
	input: script,
	encoding: 'utf8'
});
fs.rmSync(work, { recursive: true, force: true });
assert.equal(run.error, undefined, `lua could not start: ${run.error}`);
assert.equal(run.status, 0, `module roots resolve the wrong files:\n${run.stderr}`);
console.log(
	`module roots: ${cases.length} mounted Lua files resolve to their sources, ${owned.length} owned files to none`
);
