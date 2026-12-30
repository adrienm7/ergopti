// tools/test/push_gates/host_toolchain.test.cjs

/** What the toolchain guard reads of a real host, and how it refuses one unlike CI. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before the guard is loaded: it keeps the function it starts programs with.
let programs = {};
const started = [];
childProcess.spawnSync = (command, args, options) => {
	started.push([command, args, options]);
	return programs[command] ?? { error: Object.assign(new Error('absent'), { code: 'ENOENT' }) };
};
const Toolchain = require('../lib/host-toolchain.cjs');

const GOOD = { lua: { stdout: 'Lua 5.4.6  Copyright\n' }, pwsh: { stdout: '7.4.13\n' } };

/** Says something else of this process for one test. */
function assume(t, name, value) {
	const own = Object.getOwnPropertyDescriptor(process, name);
	Object.defineProperty(process, name, { ...own, value });
	t.after(() => Object.defineProperty(process, name, own));
}

/** A POSIX host of another user, with these programs. */
function host(t, given = GOOD) {
	programs = given;
	started.length = 0;
	assume(t, 'platform', 'linux');
	assume(t, 'version', 'v1.2.3');
	const { getuid } = process;
	process.getuid = () => 501;
	const saved = { USER: process.env.USER, LOGNAME: process.env.LOGNAME };
	Object.assign(process.env, { USER: 'a', LOGNAME: 'b' });
	t.after(() => {
		process.getuid = getuid;
		for (const [name, value] of Object.entries(saved))
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
	});
	t.mock.method(fs, 'readFileSync', () => 'v1.2.3\n');
}

test('the pinned Node is an exact version, with or without its letter', (t) => {
	const read = t.mock.method(fs, 'readFileSync', () => 'v22.22.2\n');
	assert.equal(Toolchain.pinnedNodeVersion(), '22.22.2');
	read.mock.mockImplementation(() => '22.22.2');
	assert.equal(Toolchain.pinnedNodeVersion(), '22.22.2');
	for (const pin of ['22', 'lts', '22.22.2-rc', 'x22.22.2']) {
		read.mock.mockImplementation(() => pin);
		assert.throws(() => Toolchain.pinnedNodeVersion(), {
			message: `.node-version holds no exact version: "${pin}"`
		});
	}
});

test('a POSIX host is asked for its Lua, its PowerShell, its user and its account', (t) => {
	host(t);
	delete process.env.LOGNAME;
	assert.deepEqual(Toolchain.probeHost(), {
		nodeVersion: '1.2.3',
		pinnedNode: '1.2.3',
		platform: 'linux',
		uid: 501,
		accountVariables: ['LOGNAME'],
		luaVersionText: 'Lua 5.4.6  Copyright',
		pwshVersionText: '7.4.13'
	});
	assert.deepEqual(started, [
		['lua', ['-v'], { encoding: 'utf8' }],
		[
			'pwsh',
			['-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()'],
			{ encoding: 'utf8' }
		]
	]);
	delete process.env.USER;
	assert.deepEqual(Toolchain.probeHost().accountVariables, ['USER', 'LOGNAME']);
});

test('a Windows host is asked for none of them', (t) => {
	host(t);
	assume(t, 'platform', 'win32');
	process.getuid = undefined;
	const facts = Toolchain.probeHost();
	assert.deepEqual([facts.luaVersionText, facts.pwshVersionText, facts.uid], [null, null, null]);
	assert.deepEqual(started, []);
});

test('a program is absent when it is not there or not executable, and any other error shows', (t) => {
	const failing = (code) => ({ error: Object.assign(new Error('cannot'), { code }) });
	host(t, { lua: failing('EACCES'), pwsh: failing('ENOENT') });
	const facts = Toolchain.probeHost();
	assert.deepEqual([facts.luaVersionText, facts.pwshVersionText], [null, null]);
	programs = { ...GOOD, lua: failing('ETIMEDOUT') };
	assert.throws(() => Toolchain.probeHost(), { message: 'cannot' });
	programs = { ...GOOD, lua: { stdout: 'a', stderr: ' b ' } };
	assert.equal(Toolchain.probeHost().luaVersionText, 'a b');
	programs = { ...GOOD, lua: { stderr: 'Lua 5.4.6' } };
	assert.equal(Toolchain.probeHost().luaVersionText, 'Lua 5.4.6');
});

test('a host like CI starts the run in silence', (t) => {
	host(t);
	const exit = t.mock.method(process, 'exit', () => {});
	const error = t.mock.method(console, 'error', () => {});
	Toolchain.requireCiEquivalentHost('test:x');
	assert.deepEqual([exit.mock.callCount(), error.mock.callCount()], [0, 0]);
});

test('another host is refused with every difference', (t) => {
	host(t, {});
	const exit = t.mock.method(process, 'exit', () => {});
	const error = t.mock.method(console, 'error', () => {});
	Toolchain.requireCiEquivalentHost('test:x');
	assert.deepEqual(exit.mock.calls[0].arguments, [2]);
	const said = error.mock.calls.map((call) => call.arguments[0]);
	assert.equal(
		said[0],
		"test:x: this host differs from the CI runners, so its reds would not be the change's reds:"
	);
	assert.match(said[1], /^ {2}- no runnable lua command/);
	assert.match(said[2], /^ {2}- no runnable pwsh on PATH/);
	assert.equal(said.length, 3);
});

test('a Lua of several lines is named by its first, beside one absent variable', () => {
	const problems = Toolchain.evaluateHost({
		nodeVersion: '1.2.3',
		pinnedNode: '1.2.3',
		platform: 'linux',
		uid: 1,
		accountVariables: ['USER'],
		luaVersionText: 'Lua 5.1\nmore',
		pwshVersionText: '7'
	});
	assert.deepEqual(problems, [
		'lua is "Lua 5.1", CI has Lua 5.4: make lua resolve to lua5.4',
		'USER unset, the CI runners set both: export them (the log sinks need the account identity)'
	]);
});
