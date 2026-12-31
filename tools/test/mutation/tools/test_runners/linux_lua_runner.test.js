// tools/test/mutation/tools/test_runners/linux_lua_runner.test.js

/**
 * ==============================================================================
 * MODULE: The Runner Of The Linux Lua Entry Points
 * DESCRIPTION:
 * Which interpreter runs an entry point on each host, and that one that is
 * missing, broken, killed or not the Linux one is never a green gate.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const { RUNTIMES, findRuntime, run } = require('../../../run-linux-lua.cjs');
const ABSENT = { error: Object.assign(new Error('spawn ENOENT'), { code: 'ENOENT' }) };
const TARGET = { status: 0, stdout: 'LuaJIT 2.1\nLinux\n' };

/** Runs an entry point with programs that end as told. */
function entry(argv, answers, options = {}) {
	const calls = [];
	const said = [];
	const spawn = (...call) => {
		calls.push(call);
		return typeof answers === 'function' ? answers(call) : answers[calls.length - 1];
	};
	const status = run(argv, {
		spawn,
		report: (line) => said.push(line),
		linuxRoot: '/linux',
		...options
	});
	return { status, calls, said };
}

test('the first Lua on PATH is the one, in the order of the driver', () => {
	assert.deepEqual(RUNTIMES, ['luajit', 'lua5.4', 'lua']);
	const asked = [];
	const found = (present) =>
		findRuntime((name, ...rest) => {
			asked.push([name, ...rest]);
			return present.includes(name) ? { status: 0 } : ABSENT;
		});
	assert.equal(found(['lua', 'lua5.4']), 'lua5.4');
	assert.deepEqual(asked, [
		['luajit', ['-v'], { encoding: 'utf8' }],
		['lua5.4', ['-v'], { encoding: 'utf8' }]
	]);
	assert.equal(found([]), null);
});

test('a Lua that is there and does not answer is an error', () => {
	const denied = Object.assign(new Error('EACCES'), { code: 'EACCES' });
	assert.throws(() => findRuntime(() => ({ error: denied, status: 0 })), {
		message: 'luajit is on PATH but "luajit -v" failed: EACCES'
	});
	assert.throws(() => findRuntime(() => ({ status: 127, stderr: 'bad library' })), {
		message: 'luajit is on PATH but "luajit -v" failed: bad library'
	});
});

test('a POSIX host runs the entry point itself and answers its status', () => {
	const { status, calls, said } = entry(['a.lua', '--x'], [{ status: 0 }, { status: 7 }], {
		platform: 'linux'
	});
	assert.equal(status, 7);
	assert.deepEqual(calls[1], [
		'luajit',
		['a.lua', '--x'],
		{ cwd: '/linux', stdio: 'inherit', windowsHide: true }
	]);
	assert.deepEqual(said, ['[run-linux-lua] luajit a.lua --x (in /linux)']);
	const real = entry(['a.lua'], [{ status: 0 }, { status: 0 }], {
		platform: 'linux',
		linuxRoot: undefined
	});
	assert.deepEqual([real.status, real.calls[1][2].cwd], [0, repoPaths.abs('ergoptia.linux')]);
});

test('an entry point that cannot run is never green', () => {
	const ended = (last) => entry(['a.lua'], [{ status: 0 }, last], { platform: 'linux' });
	const absent = ended({ error: new Error('gone'), status: 0 });
	assert.deepEqual(
		[absent.status, absent.said[1]],
		[1, '[run-linux-lua] luajit could not start: gone']
	);
	const killed = ended({ status: null, signal: 'SIGKILL' });
	assert.deepEqual(
		[killed.status, killed.said[1]],
		[1, '[run-linux-lua] luajit was killed by SIGKILL']
	);
	const none = entry(['a.lua'], () => ABSENT, { platform: 'linux' });
	assert.deepEqual([none.status, none.said], [1, ['No Lua runtime found (luajit, lua5.4, lua).']]);
	const broken = entry(['a.lua'], () => ({ status: 1, stderr: 'why' }), { platform: 'linux' });
	assert.deepEqual(
		[broken.status, broken.said],
		[1, ['[run-linux-lua] luajit is on PATH but "luajit -v" failed: why']]
	);
	const nothing = entry([], [], { platform: 'linux' });
	assert.deepEqual([nothing.status, nothing.calls], [2, []]);
	assert.match(
		nothing.said[0],
		/^usage: node tools\/test\/run-linux-lua\.cjs <entry\.lua relative to /
	);
});

test('Windows runs the entry point in WSL, once it said it is Linux', () => {
	const { status, calls, said } = entry(['a.lua', '--x'], [TARGET, { status: 3 }], {
		platform: 'win32'
	});
	assert.equal(status, 3);
	const [[program, args, options], started] = calls;
	assert.deepEqual([program, args.slice(0, 3)], ['wsl.exe', ['--exec', 'luajit', '-e']]);
	assert.equal(
		args[3],
		'assert(jit and jit.os == "Linux", "Linux LuaJIT is required"); io.write(jit.version, "\\n", jit.os, "\\n")'
	);
	assert.deepEqual(options, { encoding: 'utf8', timeout: 60000, windowsHide: true });
	assert.deepEqual(started, [
		'wsl.exe',
		['--cd', '/linux', '--exec', 'luajit', 'a.lua', '--x'],
		{ cwd: '/linux', stdio: 'inherit', windowsHide: true }
	]);
	assert.deepEqual(said, ['[run-linux-lua] LuaJIT 2.1 (Linux via WSL) a.lua --x (in /linux)']);
});

test('a WSL without the Linux LuaJIT is refused with what it said', () => {
	const refused = (probe) => {
		const { status, calls, said } = entry(['a.lua'], [probe], { platform: 'win32' });
		assert.deepEqual([status, calls.length], [1, 1]);
		return said[0].replace('[run-linux-lua] ', '');
	};
	const needs = 'Windows Linux gates require Linux LuaJIT in the default WSL distribution: ';
	assert.equal(refused({ error: new Error('no wsl.exe'), status: 0 }), `${needs}no wsl.exe`);
	assert.equal(refused({ status: 1, stderr: 'no luajit' }), `${needs}no luajit`);
	assert.equal(refused({ status: 5, stderr: '' }), `${needs}exit 5`);
	const unsaid = 'WSL did not acknowledge a Linux LuaJIT target and version.';
	for (const stdout of [
		'LuaJIT 2.1\nLinux\nmore',
		'LuaJIT 2.1\nWindows',
		'Lua 5.4\nLinux',
		'x LuaJIT 2.1\nLinux',
		'Linux',
		null
	])
		assert.equal(refused({ status: 0, stdout }), unsaid);
});

test('the command answers the status of its entry point', () => {
	const process_ = fakeProcess({ argv: ['node', 'x', 'a.lua'], platform: 'linux' });
	load(tool('test', 'run-linux-lua.cjs'), {
		main: true,
		process: process_,
		fakes: { child_process: { spawnSync: (_, args) => ({ status: args[0] === '-v' ? 0 : 4 }) } }
	});
	assert.equal(process_.exitCode, 4);
});
