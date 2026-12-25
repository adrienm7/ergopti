// tools/test/mutation/tools/dev/doctor.test.js

/**
 * ==============================================================================
 * MODULE: Host Doctor Tests
 * DESCRIPTION:
 * The mise reader, the pin rule, every problem the diagnosis names, the probe
 * with a fake host and the command line's report and exit code.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { load, tool, exitCode, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

// Two platforms' checks: only this platform's needs are probed, each once, sorted
const CHECKS = [
	{ requires: ['symlink', 'pwsh'] },
	{ platforms: ['linux'], requires: ['lua'] },
	{ platforms: ['win32'], requires: ['store'] },
	{ platforms: ['darwin', 'linux'], requires: ['pwsh'] },
	{}
];

/** Loads the doctor on a fake host. */
function doctor({
	platform = 'linux',
	outputs = {},
	files = {},
	modules = true,
	main = false,
	missing = [],
	hostProblems = [],
	wine = null,
	checks = CHECKS,
	console: console_ = fakeConsole()
} = {}) {
	const spawns = [];
	const asked = [];
	const fs = fakeFs({
		'/root/mise.toml': '[tools]\nnode = "22.1.0"\n',
		'/root/.python-version': ' 3.12.1\n',
		...files
	});
	if (modules) fs.dirs.add('/root/node_modules');
	const loaded = load(tool('dev', 'doctor.cjs'), {
		main,
		console: console_,
		process: fakeProcess({ platform, version: 'v22' }),
		fakes: {
			fs,
			os: { platform: () => 'plat', arch: () => 'arm' },
			child_process: {
				spawnSync: (command, args, options) => {
					spawns.push([command, args, options]);
					const key = [command, ...args].join(' ');
					const value = outputs[key];
					if (value === undefined) return { status: null, error: new Error('ENOENT') };
					return typeof value === 'string' ? { status: 0, stdout: value } : value;
				}
			},
			'../test/lib/host-toolchain.cjs': {
				evaluateHost: (host) => {
					asked.push(['evaluate', host]);
					return hostProblems;
				},
				probeHost: () => 'HOST'
			},
			'../test/lib/host-prerequisites.cjs': {
				missingPrerequisites: (...args) => {
					asked.push(['prerequisites', ...args]);
					return missing;
				}
			},
			'../test/lib/wine-host.cjs': { unavailable: () => wine },
			'../test/lib/js-feature-inventory.cjs': {
				loadInventory: (root) => {
					asked.push(['inventory', root]);
					return { checks };
				}
			},
			'../lib/repo-paths.cjs': { REPO_ROOT: '/root' }
		}
	});
	return { ...loaded, spawns, asked, fs };
}

const api = doctor().exports;

test('mise.toml gives the [tools] table only', () => {
	const text = [
		'x = "0"',
		'[env]',
		'y = "1"',
		'  [tools]  # pins',
		'',
		'# c = "3"',
		'node = "22.1.0" # why',
		'"npm:@a/b_c.d-e"="1"',
		'lua  =  "5.4"',
		'[other]',
		'z = "2"'
	].join('\n');
	assert.throws(() => api.parseMiseTools(text), {
		message: 'mise.toml: unreadable tools line « "npm:@a/b_c.d-e"="1" »'
	});
	assert.deepEqual(api.parseMiseTools(text.replace('"npm:@a/b_c.d-e"', '"npm:a/b_c.d-e"')), {
		node: '22.1.0',
		'npm:a/b_c.d-e': '1',
		lua: '5.4'
	});
});

test('a tools line that is not name = "version" is refused', () => {
	for (const line of ['node = 22', 'node = ""', 'x node = "1"', 'node = "1" x', 'node "1"'])
		assert.throws(
			() => api.parseMiseTools(`[tools]\n  ${line}  `),
			{ message: `mise.toml: unreadable tools line « ${line} »` },
			line
		);
});

test('a version satisfies its exact pin or a shorter prefix', () => {
	assert.equal(api.satisfies('5.4', '5.4'), true);
	assert.equal(api.satisfies('5.4.6', '5.4'), true);
	assert.equal(api.satisfies('5.40', '5.4'), false);
	assert.equal(api.satisfies('5', '5.4'), false);
	assert.equal(api.satisfies(null, '5.4'), false);
});

const HEALTHY = {
	host: 'H',
	mise: { node: '22', lua: '5.4', other: '9' },
	versions: { node: '22.1.0', lua: '5.4.6', python: '3.12.1' },
	pythonPin: '3.12',
	storeStub: null,
	missing: [],
	wine: null,
	hooksPath: '.husky',
	dependencies: true
};

test('a ready host has no problem', () => {
	assert.deepEqual(api.diagnose(HEALTHY), []);
	assert.deepEqual(api.diagnose({ ...HEALTHY, versions: { python: null } }), []);
});

test('every problem is named with its fix, in order', () => {
	const run = doctor({ hostProblems: ['host says'] });
	const problems = run.exports.diagnose({
		host: 'H',
		mise: { node: '22.2', lua: '5.4', ghost: '1' },
		versions: { node: '22.1.0', lua: null, python: '3.11.0' },
		pythonPin: '3.12',
		storeStub: 'C:\\stub',
		missing: [
			{ name: 'a', why: 'b' },
			{ name: 'c', why: 'd' }
		],
		wine: 'no wine',
		hooksPath: null,
		dependencies: false
	});
	assert.deepEqual(problems, [
		'host says',
		'node 22.1.0 runs, mise.toml pins 22.2: run mise install',
		'lua is not installed, mise.toml pins 5.4: run mise install',
		'python 3.11.0 runs, .python-version pins 3.12: run mise install or uv python install',
		'python3 resolves to the Microsoft Store stub (C:\\stub): turn off its App execution alias in Settings, then install Python 3.12',
		'a: b',
		'c: d',
		'the Windows suite is deferred on this host: no wine',
		'git hooks are not installed (core.hooksPath is « unset »): run npx husky install',
		'node_modules is missing: run npm ci'
	]);
	assert.deepEqual(run.asked, [['evaluate', 'H']]);
	assert.deepEqual(api.diagnose({ ...HEALTHY, hooksPath: '.git' }), [
		'git hooks are not installed (core.hooksPath is « .git »): run npx husky install'
	]);
});

test('the Microsoft Store stub is recognised by its alias folder', () => {
	for (const path of [
		'C:\\a\\Microsoft\\WindowsApps\\python.exe',
		'C:/Microsoft/WindowsApps/python3.exe',
		'x\\microsoft\\windowsapps\\PYTHON3'
	])
		assert.ok(api.STORE_STUB.test(path), path);
	for (const path of [
		'C:\\Microsoft\\WindowsApps\\python4.exe',
		'C:\\Microsoft\\WindowsApps\\python.exe.bak',
		'C:\\MicrosoftWindowsApps\\python.exe',
		'C:\\Microsoft\\WindowsAppspython.exe',
		'xMicrosoft\\WindowsApps\\python.exe',
		'C:\\Microsoft\\WindowsApps\\pythonexe'
	])
		assert.ok(!api.STORE_STUB.test(path), path);
});

test('the Linux probe reads the pins, the tools, the hooks and Wine', () => {
	const run = doctor({
		missing: ['m'],
		wine: 'why',
		outputs: {
			'lua -v': { status: 0, stdout: '', stderr: 'Lua 5.4.6  Copyright 1.2\n' },
			'luajit -v': 'LuaJIT 2.1.1700000000 --',
			'python3 --version': 'Python 3.12\n',
			'git config --get core.hooksPath': ' .husky\n'
		}
	});
	assert.deepEqual(run.exports.probe(), {
		host: 'HOST',
		mise: { node: '22.1.0' },
		pythonPin: '3.12.1',
		versions: { lua: '5.4.6', luajit: '2.1.1700000000', python: '3.12' },
		storeStub: null,
		missing: ['m'],
		wine: 'why',
		hooksPath: '.husky',
		dependencies: true
	});
	assert.deepEqual(run.asked, [
		['inventory', '/root'],
		['prerequisites', ['lua', 'pwsh', 'symlink'], { hostedCi: false }]
	]);
	assert.deepEqual(run.spawns[0], [
		'lua',
		['-v'],
		{ encoding: 'utf8', cwd: '/root', windowsHide: true, timeout: 20000 }
	]);
	assert.equal(run.spawns.length, 4);
});

test('a command that fails or prints no version gives null', () => {
	const run = doctor({
		modules: false,
		outputs: {
			'lua -v': { status: 1, stdout: 'Lua 5.4' },
			'luajit -v': 'no version 7 here',
			'python3 --version': { status: 0, error: new Error('x'), stdout: '3.1' }
		}
	});
	const facts = run.exports.probe();
	assert.deepEqual(facts.versions, { lua: null, luajit: null, python: null });
	assert.equal(facts.hooksPath, null);
	assert.equal(facts.dependencies, false);
});

test('Windows probes python and the Store stub, not Lua or Wine', () => {
	const run = doctor({
		platform: 'win32',
		wine: 'why',
		outputs: {
			'where python3':
				'C:\\py\\python3.exe\n C:\\x\\Microsoft\\WindowsApps\\python3.exe \nC:\\z\\python3.exe',
			'python --version': 'Python 3.12.1'
		}
	});
	const facts = run.exports.probe();
	assert.deepEqual(facts.versions, { python: '3.12.1' });
	assert.equal(facts.storeStub, 'C:\\x\\Microsoft\\WindowsApps\\python3.exe');
	assert.equal(facts.wine, null);
	const clean = doctor({ platform: 'win32', outputs: { 'where python3': 'C:\\python3.exe' } });
	assert.equal(clean.exports.probe().storeStub, null);
	assert.equal(doctor({ platform: 'win32' }).exports.probe().storeStub, null);
});

test('macOS probes Lua without asking where or Wine', () => {
	const run = doctor({ platform: 'darwin', wine: 'why' });
	const facts = run.exports.probe();
	assert.equal(facts.wine, null);
	assert.deepEqual(
		run.spawns.map((s) => s[0]),
		['lua', 'luajit', 'python3', 'git']
	);
});

const READY = {
	'python3 --version': 'Python 3.12.1',
	'git config --get core.hooksPath': '.husky'
};

test('the command reports a ready host', () => {
	const console_ = fakeConsole();
	assert.equal(
		exitCode(() => doctor({ main: true, outputs: READY, console: console_ })),
		-1
	);
	assert.deepEqual(console_.lines, [['log', 'doctor: ok (plat arm, Node v22)']]);
});

test('the command lists the problems and exits 1', () => {
	const console_ = fakeConsole();
	const code = exitCode(() =>
		doctor({ main: true, outputs: READY, modules: false, wine: 'w', console: console_ })
	);
	assert.equal(code, 1);
	assert.deepEqual(console_.lines, [
		['error', 'doctor: 2 problem(s) on this host:'],
		['error', '  - the Windows suite is deferred on this host: w'],
		['error', '  - node_modules is missing: run npm ci']
	]);
});

test('requiring the module probes nothing', () => {
	const run = doctor();
	assert.deepEqual(run.spawns, []);
	assert.deepEqual(run.console.lines, []);
});

test('versions keep every digit and a silent command gives an empty answer', () => {
	const run = doctor({
		outputs: {
			'lua -v': 'Lua 15.4',
			'git config --get core.hooksPath': { status: 0, stdout: '' }
		}
	});
	const facts = run.exports.probe();
	assert.equal(facts.versions.lua, '15.4');
	assert.equal(facts.hooksPath, '');
});
