// tools/test/mutation/tools/mutation-lanes/lua-hooks.test.js

/**
 * ==============================================================================
 * MODULE: Lua Hooks of the Mutation Lane
 * DESCRIPTION:
 * The line recorder, the first-red stop and the load check, run by the real
 * interpreters: what is recorded is what a test executed, and a red test ends
 * the runner, never a process the test started.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { write } from './lib/repository.js';

const MUTATION = fileURLToPath(new URL('../../../../mutation/', import.meta.url));
const INTERPRETERS = ['luajit', 'lua'].filter(
	(name) => spawnSync(name, ['-v']).error === undefined
);
const skip = INTERPRETERS.length < 2 && 'needs luajit and lua';

/** Runs a script of a temporary folder under a hook; returns its output and records. */
function hooked(interpreter, hook, files, { script = 'main.lua', env = {} } = {}) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-hook-')));
	try {
		write(base, files);
		const out = path.join(base, 'out');
		const result = spawnSync(interpreter, [script], {
			cwd: base,
			encoding: 'utf8',
			timeout: 20000,
			env: {
				...process.env,
				LUA_INIT: `@${path.join(MUTATION, hook)}`,
				ERGOPTI_MUTATION_SANDBOX: base,
				ERGOPTI_MUTATION_HOME: base,
				ERGOPTI_MUTATION_COVERAGE: out,
				ERGOPTI_MUTATION_COVERAGE_WHOLE: '0',
				...env
			}
		});
		const all = fs.existsSync(out) ? fs.readFileSync(out, 'utf8').split('\n') : [];
		const rows = all.filter((row) => !row.includes('coverage.lua'));
		const lines = {};
		for (const row of rows.filter(Boolean)) {
			const [source, list] = row.split('\t');
			lines[source.replace(/^\.\//, '')] =
				list === '*'
					? '*'
					: list
							.split(',')
							.map(Number)
							.sort((a, b) => a - b);
		}
		return { ...result, lines, rows: rows.filter(Boolean).length };
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const PROGRAM = {
	'main.lua': `local mod = require("mod")
local co = coroutine.create(function()
	mod.one()
end)
assert(coroutine.resume(co))
coroutine.wrap(function()
	mod.two()
end)()
load("return 1")()
os.exit(0)
`,
	'mod.lua': `local M = {}
function M.one()
	return 1
end
function M.two()
	return 2
end
function M.never()
	return 3
end
return M
`
};

test('the lines a script and its coroutines execute are recorded', { skip }, () => {
	for (const interpreter of INTERPRETERS) {
		const { status, lines } = hooked(interpreter, 'coverage.lua', PROGRAM);
		assert.equal(status, 0, interpreter);
		assert.ok(lines['mod.lua'].includes(3), `${interpreter} coroutine.create`);
		assert.ok(lines['mod.lua'].includes(6), `${interpreter} coroutine.wrap`);
		assert.equal(lines['mod.lua'].includes(9), false, interpreter);
		assert.ok(lines['main.lua'].includes(1) && lines['main.lua'].includes(9), interpreter);
		assert.deepEqual(Object.keys(lines).sort(), ['main.lua', 'mod.lua'], interpreter);
	}
});

test('a script ending with os.exit keeps its status and its records, appended', { skip }, () => {
	for (const interpreter of INTERPRETERS) {
		const files = { 'main.lua': 'local x = 1\nos.exit(3)\n', out: 'old.lua\t4\n' };
		const { status, lines } = hooked(interpreter, 'coverage.lua', files);
		assert.equal(status, 3, interpreter);
		assert.deepEqual(lines, { 'old.lua': [4], 'main.lua': [1, 2] }, interpreter);
	}
});

test('a broken line recorder measures the whole files a test loads', { skip }, () => {
	const files = {
		'main.lua': `require("a")
loadfile("b.lua")()
dofile("c.lua")
assert(loadfile("absent.lua") == nil)
os.exit(0)
`,
		'a.lua': 'return true\n',
		'b.lua': 'return 2\n',
		'c.lua': 'return 3\n'
	};
	for (const interpreter of INTERPRETERS) {
		const env = { ERGOPTI_MUTATION_COVERAGE_WHOLE: '1' };
		const { status, lines } = hooked(interpreter, 'coverage.lua', files, { env });
		assert.equal(status, 0, interpreter);
		assert.equal(lines['a.lua'], '*', interpreter);
		assert.equal(lines['b.lua'], '*', interpreter);
		assert.equal(lines['c.lua'], '*', interpreter);
		assert.equal(lines['mod.lua'], undefined);
	}
});

test('the recorder refuses to run without a file to write', { skip }, () => {
	for (const interpreter of INTERPRETERS) {
		const result = spawnSync(interpreter, ['-e', 'x=1'], {
			encoding: 'utf8',
			env: {
				...process.env,
				LUA_INIT: `@${path.join(MUTATION, 'coverage.lua')}`,
				ERGOPTI_MUTATION_COVERAGE: undefined
			}
		});
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /the coverage output path is required/);
	}
});

const RUNNER = `print("before", 1)
print(nil)
print("a FAIL in the middle")
print(os.getenv("RED"), "detail")
print("after")
`;

/** The output and status of a runner printing one line. */
const printed = (interpreter, red, script = 'tests/run.lua') =>
	hooked(interpreter, 'failfast.lua', { [script]: RUNNER }, { script, env: { RED: red } });

test('the first red line ends the runner with what it printed', { skip }, () => {
	for (const interpreter of INTERPRETERS) {
		for (const red of ['  FAIL a test', '  ! LOAD FAILURE a file']) {
			const { status, stdout } = printed(interpreter, red);
			assert.equal(status, 1, `${interpreter} ${red}`);
			assert.equal(stdout, `before\t1\nnil\na FAIL in the middle\n${red}\tdetail\n`);
		}
		const green = printed(interpreter, '  PASS a test');
		assert.equal(green.status, 0);
		assert.match(green.stdout, /after\n$/);
	}
});

test('only the runner is ended, never a process a test started', { skip }, () => {
	for (const interpreter of INTERPRETERS) {
		const { status, stdout } = printed(interpreter, '  FAIL x', 'child.lua');
		assert.equal(status, 0);
		assert.match(stdout, /after\n$/);
		const bare = spawnSync(interpreter, ['-e', 'print("  FAIL x") print("after")'], {
			encoding: 'utf8',
			env: { ...process.env, LUA_INIT: `@${path.join(MUTATION, 'failfast.lua')}` }
		});
		assert.equal(bare.stdout, '  FAIL x\nafter\n');
	}
});

test('the load check answers each file in order and needs a list', { skip }, () => {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-loads-'));
	try {
		write(base, { good: 'return 1', bad: 'return (', list: 'good\nbad\ngood\n' });
		const loads = path.join(MUTATION, 'loads.lua');
		for (const interpreter of INTERPRETERS) {
			const run = (...args) =>
				spawnSync(interpreter, [loads, ...args], { cwd: base, encoding: 'utf8' });
			assert.equal(run('list').stdout, '1\n0\n1\n');
			const bare = run();
			assert.notEqual(bare.status, 0);
			assert.match(bare.stderr, /usage: lua loads\.lua <list file>/);
		}
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
});
