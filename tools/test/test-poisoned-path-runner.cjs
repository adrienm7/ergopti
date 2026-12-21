// tools/test/test-poisoned-path-runner.cjs

/**
 * ==============================================================================
 * MODULE: Poisoned PATH Runner Guard
 * DESCRIPTION:
 * The behavioural half of decision-absolute-command-paths. The macOS and Linux
 * Lua runners install the shared runner_poisoned_path.lua: every shell command
 * a production source starts runs with poisoned fakes of ls, rm, find,
 * defaults, plutil, grep and the other common programs first on PATH, and a
 * run in which a fake was called fails. This check proves the mechanism, so
 * the suites cannot pass because the poison quietly stopped working:
 *
 * 1. a production source that runs a bare `ls` is caught and fails the run;
 * 2. the same source naming `/bin/ls` reaches the real program;
 * 3. a test's own fixture command keeps the real PATH;
 * 4. a source the static gate lists as pending, or under a pending folder, is
 *    not poisoned;
 * 5. both runners install the guard before any module loads;
 * 6. the guard names the native function each wrapper hands its calls to, so
 *    a test that requires native process I/O sees through the guard.
 * 7. no Lua test reads io.popen or os.execute itself for a C function: the
 *    guard makes both Lua, so each such check goes through native().
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

// Every driver path comes from the manifest ids, so a moved folder needs no edit.
const SHARED_REL = repoPaths.rel('ergoptia.shared');
const MACOS_REL = repoPaths.rel('ergoptia.macos');
const MODULE_REL = path.posix.join(SHARED_REL, 'tests', 'lua', 'core', 'runner_poisoned_path.lua');
const REPO_PATHS_REL = path.posix.join(SHARED_REL, 'core', 'text', 'engine', 'repo_paths.lua');
const ALLOWLIST_REL = repoPaths.rel('tools.test', 'absolute-command-paths-allowlist.json');
const PROBE_REL = path.posix.join(MACOS_REL, 'probe_module.lua');

if (process.platform === 'win32') {
	console.log(
		'poisoned PATH runner: not run on Windows (the Lua runners poison POSIX shells only)'
	);
	process.exit(0);
}

/**
 * Writes one file, creating its folder.
 * @param {string} file Absolute path.
 * @param {string} text Content.
 */
function write(file, text) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text);
}

/**
 * Runs a scenario in a scratch repository laid out like this one: a production
 * module and a test fixture each start one command after the guard installs.
 * @param {string} productionCommand Command the production module runs.
 * @param {string[]} pending Pending file templates (a manifest id in braces, then a path).
 * @param {string[]} prefixes Pending folder templates.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function scenario(productionCommand, pending = [], prefixes = []) {
	const repo = fs.mkdtempSync(path.join(os.tmpdir(), 'poisoned-path-'));
	const at = (rel) => path.join(repo, rel);
	write(
		at(ALLOWLIST_REL),
		JSON.stringify({
			entries: [],
			pendingPrefixes: prefixes.map((prefix) => ({ prefix, reason: 'x' })),
			pending: pending.map((file) => ({ file, count: 1, reason: 'x' }))
		})
	);
	write(
		at(MODULE_REL),
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'tests', 'lua', 'core', 'runner_poisoned_path.lua'),
			'utf8'
		)
	);
	write(
		at(REPO_PATHS_REL),
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'core', 'text', 'engine', 'repo_paths.lua'),
			'utf8'
		)
	);
	write(
		at(PROBE_REL),
		`return function() local p = io.popen(${JSON.stringify(productionCommand + ' 2>/dev/null')}); ` +
			'local out = p:read("a"); p:close(); return out end\n'
	);
	const fixture = path.join(at(MACOS_REL), 'tests', 'fixture.lua');
	write(
		fixture,
		'return function() local p = io.popen("ls / 2>/dev/null"); local out = p:read("a"); p:close(); return out end\n'
	);
	const main = path.join(at(MACOS_REL), 'main.lua');
	write(
		main,
		[
			`package.path = ${JSON.stringify(path.join(at(SHARED_REL), '?.lua'))} .. ";" .. package.path`,
			'local native_popen, native_execute = io.popen, os.execute',
			`assert(require("tests.lua.core.runner_poisoned_path").install(${JSON.stringify(at(repoPaths.expand('{ergoptia}')))}))`,
			'local Poisoned = require("tests.lua.core.runner_poisoned_path")',
			'io.write("native=", tostring(io.popen ~= native_popen and Poisoned.native(io.popen) == native_popen',
			'\tand Poisoned.native(os.execute) == native_execute and Poisoned.native(print) == print), "\\n")',
			`local production = dofile(${JSON.stringify(at(PROBE_REL))})`,
			`local fixture = dofile(${JSON.stringify(fixture)})`,
			'io.write("production=", tostring(#production() > 0), "\\n")',
			'io.write("fixture=", tostring(#fixture() > 0), "\\n")',
			'os.exit(0)',
			''
		].join('\n')
	);
	const lua = spawnSync('lua', [main], { encoding: 'utf8' });
	fs.rmSync(repo, { recursive: true, force: true });
	assert.equal(lua.error, undefined, `lua could not start: ${lua.error}`);
	return lua;
}

const esc = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const bare = scenario('ls /');
assert.equal(
	bare.status,
	1,
	`a bare ls from production must fail the run; stdout: ${bare.stdout} stderr: ${bare.stderr}`
);
assert.match(bare.stderr, /1 production command\(s\) named a program without its absolute path/);
assert.match(bare.stderr, new RegExp(`^ {2}ls {2}from ${esc(PROBE_REL)}:1 `, 'm'));
assert.match(bare.stdout, /production=false/, 'the poisoned ls must not list the folder');
assert.match(bare.stdout, /fixture=true/, "a test fixture's own command keeps the real PATH");
assert.match(
	bare.stdout,
	/native=true/,
	'the guard must name the native io.popen and os.execute it wraps, for tests that require native process I/O'
);

const absolute = scenario('/bin/ls /');
assert.equal(absolute.status, 0, `/bin/ls must pass; stderr: ${absolute.stderr}`);
assert.match(absolute.stdout, /production=true/, '/bin/ls reaches the real program');

const pending = scenario('ls /', ['{ergoptia.macos}/probe_module.lua']);
assert.equal(pending.status, 0, `a pending source is not poisoned; stderr: ${pending.stderr}`);

const pendingFolder = scenario('ls /', [], ['{ergoptia.macos}/']);
assert.equal(
	pendingFolder.status,
	0,
	`a source under a pending folder is not poisoned; stderr: ${pendingFolder.stderr}`
);

for (const template of ['{ergoptia.macos}', '{ergoptia.linux}']) {
	const id = template.slice(1, -1);
	const runner = fs.readFileSync(repoPaths.abs(id, 'tests', 'run.lua'), 'utf8');
	const home = runner.indexOf('require("tests.lua.core.runner_home").isolate()');
	const poison = runner.indexOf(
		'require("tests.lua.core.runner_poisoned_path").install(drivers_root)'
	);
	const firstTest = runner.indexOf('require("tests.helpers")');
	assert.ok(
		home >= 0 && poison > home,
		`${id} tests/run.lua must install the poisoned PATH after the home isolation`
	);
	assert.ok(
		firstTest < 0 || poison < firstTest,
		`${id} tests/run.lua must install the poisoned PATH before any test helper loads`
	);
}

// Both drivers' tests: a direct getinfo of io.popen or os.execute sees the
// guard's Lua wrapper and fails every run, as native-fixture-sqlite-exit did.
const directNative = /debug\.getinfo\(\s*(io\.popen|os\.execute)\s*,/;
const directReads = [];
const walk = (folder) => {
	for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
		const file = path.join(folder, entry.name);
		if (entry.isDirectory()) walk(file);
		else if (entry.name.endsWith('.lua'))
			fs.readFileSync(file, 'utf8')
				.split('\n')
				.forEach((line, index) => {
					if (directNative.test(line))
						directReads.push(`${path.relative(repoPaths.REPO_ROOT, file)}:${index + 1}`);
				});
	}
};
for (const id of ['ergoptia.macos', 'ergoptia.linux', 'ergoptia.shared'])
	walk(repoPaths.abs(id, 'tests'));
assert.deepEqual(
	directReads,
	[],
	'read the native process opener through runner_poisoned_path.native(), never directly'
);

console.log(
	'poisoned PATH runner: OK (bare name caught, absolute path passes, fixtures and pending files untouched, both runners install it, natives named, no direct native reads)'
);
