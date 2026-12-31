// tools/test/push_gates/host_prerequisites.test.cjs

/**
 * ==============================================================================
 * MODULE: Host Prerequisite Probes Units
 * DESCRIPTION:
 * A missing prerequisite turns a red check into « not run here ». These hold that
 * each probe asks the program itself, and that only its true absence counts. The
 * programs are doubles, so every host answers alike.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');
const { onPlatform } = require('./helpers/host.cjs');

// Before the probes are loaded: they keep the function they start programs with.
let programs = {};
const started = [];
childProcess.spawnSync = (command, args, options) => {
	started.push([command, args, options]);
	const answer = programs[command];
	if (answer === undefined) return { error: new Error('ENOENT'), status: null };
	return typeof answer === 'function' ? answer(args) : { status: 0, stdout: '', ...answer };
};
const Capabilities = require('../lib/host-capabilities.cjs');
let isLinkable = true;
Capabilities.canCreateSymlinks = () => isLinkable;
const { GATE_REQUIRES, PROBES, missingPrerequisites } = require('../lib/host-prerequisites.cjs');

/** What a probe answers over these programs, and the commands it started. */
function probe(name, answers) {
	programs = answers;
	started.length = 0;
	return { why: PROBES[name](), ran: started.map(([command, args]) => [command, ...args]) };
}

// Each command, and what it is started with.
const COMMANDS = [
	'python3 --version',
	'pwsh -NoProfile -Command exit 0',
	'javac -version',
	'lua -v',
	'lua5.4 -v',
	'luajit -v',
	'makensis -VERSION',
	'xmllint --version',
	'7z i',
	'bzip2 --help',
	'cc --version',
	'go version',
	'cargo --version',
	'sqlite3 --version',
	'dpkg-deb --version'
];

test('a command is there when it runs and ends well', () => {
	for (const line of COMMANDS) {
		const [command] = line.split(' ');
		const { why: absence, ran } = probe(command, { [command]: {} });
		assert.deepEqual([absence, ran.map((words) => words.join(' '))], [null, [line]]);
		const why = `no working ${command} on PATH`;
		assert.equal(probe(command, {}).why, why);
		assert.equal(probe(command, { [command]: { status: 1 } }).why, why);
		assert.equal(probe(command, { [command]: { error: new Error('late') } }).why, why);
	}
	const [, , options] = started[0];
	assert.deepEqual(options, {
		encoding: 'utf8',
		timeout: 60000,
		windowsHide: true,
		cwd: os.tmpdir()
	});
});

test('any Python will do for a check that takes either', () => {
	assert.equal(probe('python', { python3: {} }).why, null);
	assert.deepEqual(probe('python', { python: {} }), {
		why: null,
		ran: [
			['python3', '--version'],
			['python', '--version']
		]
	});
	assert.equal(probe('python', {}).why, 'no working python3 or python on PATH');
});

test('the LLVM programs are all needed, and the absent ones are named', () => {
	const all = { clang: {}, 'lld-link': {}, 'llvm-rc': {} };
	assert.deepEqual(probe('llvm', all), {
		why: null,
		ran: [
			['clang', '--version'],
			['lld-link', '--version'],
			['llvm-rc', '/?']
		]
	});
	assert.equal(probe('llvm', { 'lld-link': {} }).why, 'no working clang, llvm-rc on PATH');
});

test('zstd and Meson are asked to run', () => {
	assert.deepEqual(probe('zstd', { zstd: {} }), { why: null, ran: [['zstd', '--version']] });
	assert.equal(probe('zstd', {}).why, 'no zstd on PATH (install-cloud-host.sh)');
	assert.deepEqual(probe('meson', { python3: {} }), {
		why: null,
		ran: [['python3', '-c', 'import mesonbuild']]
	});
	assert.match(probe('meson', { python3: { status: 1 } }).why, /^python3 has no mesonbuild module/);
});

test('an account that cannot link says how to run the check', (t) => {
	t.after(() => (isLinkable = true));
	assert.equal(probe('symlink', {}).why, null);
	isLinkable = false;
	assert.equal(
		probe('symlink', {}).why,
		'this account cannot create symlinks (EPERM); enable Developer Mode to run it here'
	);
});

test('long paths are a setting of Git on Windows alone', (t) => {
	onPlatform(t, 'linux');
	assert.deepEqual(probe('git-long-paths', {}), { why: null, ran: [] });
	onPlatform(t, 'win32');
	const set = probe('git-long-paths', { git: { stdout: 'true\n' } });
	assert.deepEqual(set, { why: null, ran: [['git', 'config', '--get', 'core.longpaths']] });
	assert.deepEqual(started[0][2], { encoding: 'utf8', cwd: os.tmpdir(), windowsHide: true });
	for (const git of [{ stdout: 'false\n' }, { status: 1, stdout: 'true' }])
		assert.equal(
			probe('git-long-paths', { git }).why,
			'git core.longpaths is not true, so git refuses paths over 260 characters'
		);
});

/** Puts these files on PATH, in one folder each; `elf` files are compiled programs. */
function onPath(t, ...folders) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-path-'));
	const saved = process.env.PATH;
	t.after(() => {
		process.env.PATH = saved;
		fs.rmSync(root, { recursive: true, force: true });
	});
	process.env.PATH = folders
		.map((files, index) => {
			const folder = path.join(root, String(index));
			fs.mkdirSync(folder);
			for (const [name, kind] of Object.entries(files))
				fs.writeFileSync(path.join(folder, name), kind === 'elf' ? '\x7fELF…' : '#!/bin/sh');
			return folder;
		})
		.join(path.delimiter);
	return root;
}
const PACKAGED = { luajit: 'elf', curl: 'elf', sqlite3: 'elf', openssl: 'elf', zstd: 'elf' };

test('a packaged program is the first of its name on PATH, and a compiled one', (t) => {
	onPath(t, {}, PACKAGED, { curl: 'script' });
	assert.deepEqual(probe('linux-packaging-host', { 'pkg-config': {} }), {
		why: null,
		ran: [['pkg-config', '--exists', 'libcrypto', 'gobject-introspection-1.0']]
	});
	assert.equal(
		probe('linux-packaging-host', {}).why,
		'pkg-config finds no libcrypto and gobject-introspection-1.0'
	);
	onPath(t, { curl: 'script', zstd: 'script' }, PACKAGED);
	assert.equal(
		probe('linux-packaging-host', { 'pkg-config': {} }).why,
		'PATH gives no native program for curl, zstd'
	);
	onPath(t, { ...PACKAGED });
	fs.rmSync(path.join(process.env.PATH, 'openssl'));
	assert.match(probe('linux-packaging-host', { 'pkg-config': {} }).why, /program for openssl$/);
	const here = process.cwd();
	onPath(t, PACKAGED);
	process.chdir(process.env.PATH);
	t.after(() => process.chdir(here));
	delete process.env.PATH;
	assert.match(
		probe('linux-packaging-host', {}).why,
		/luajit, curl, sqlite3, openssl, zstd$/,
		'without PATH, the current folder is not one'
	);
});

test('the managed curl is the file its variable names', (t) => {
	const name = 'ERGOPTI_MANAGED_NATIVE_MODERN_CURL';
	const saved = process.env[name];
	t.after(() => {
		if (saved === undefined) delete process.env[name];
		else process.env[name] = saved;
	});
	process.env[name] = __filename;
	assert.equal(probe('managed-curl', {}).why, null);
	for (const value of [undefined, path.join(__dirname, 'absent')]) {
		if (value === undefined) delete process.env[name];
		else process.env[name] = value;
		assert.match(probe('managed-curl', {}).why, new RegExp(`^${name} names no curl built by`));
	}
});

test('a Nix store is used only when it is of this user', { skip: !process.getuid }, (t) => {
	const mine = process.getuid();
	const owners = { '/nix/store': mine, '/nix/var/nix': mine };
	let isInstalled = false;
	t.mock.method(fs, 'existsSync', (file) => isInstalled && file === '/usr/bin/nix');
	t.mock.method(fs, 'statSync', (folder) => {
		if (owners[folder] === undefined) throw new Error(`no ${folder}`);
		return { uid: owners[folder] };
	});
	assert.equal(probe('nix-single-user', {}).why, 'no /usr/bin/nix');
	isInstalled = true;
	assert.equal(probe('nix-single-user', {}).why, null);
	for (const folder of Object.keys(owners)) {
		owners[folder] = mine + 1;
		assert.equal(
			probe('nix-single-user', {}).why,
			`${folder} belongs to another user, and the gate never adopts a shared store`
		);
		owners[folder] = mine;
	}
	delete owners['/nix/var/nix'];
	assert.equal(probe('nix-single-user', {}).why, 'no single-user Nix store: no /nix/var/nix');
});

test('each native gate names what only its host can give it', () => {
	assert.deepEqual(GATE_REQUIRES, {
		'linux-nix-native': ['nix-single-user'],
		'linux-updater-temp-native': ['zstd', 'meson'],
		'linux-updater-archive-native': ['zstd', 'linux-packaging-host', 'managed-curl'],
		'linux-managed-http-native': ['managed-curl'],
		'linux-runtime-native': ['zstd'],
		'linux-portable-network-native': ['zstd', 'linux-packaging-host'],
		site: ['chromium'],
		'rename-drill': ['luajit', 'lua5.4', 'makensis', 'xmllint', 'sqlite3']
	});
});

test('only what is absent is missing, and an unknown name is an error', () => {
	const probes = { here: () => null, gone: () => 'no such tool' };
	const asked = (names, options) => missingPrerequisites(names, { hostedCi: false, ...options });
	assert.deepEqual(asked(['here', 'gone'], { probes }), [{ name: 'gone', why: 'no such tool' }]);
	assert.deepEqual(asked(['gone'], { probes, hostedCi: true }), []);
	assert.deepEqual(asked([], { probes }), []);
	assert.throws(() => asked(['toString'], { probes }), {
		message: 'unknown host prerequisite toString'
	});
});

test('the host is probed once for each name, and never on a hosted runner', (t) => {
	const saved = process.env.GITHUB_ACTIONS;
	t.after(() => {
		if (saved === undefined) delete process.env.GITHUB_ACTIONS;
		else process.env.GITHUB_ACTIONS = saved;
	});
	programs = { go: {} };
	started.length = 0;
	process.env.GITHUB_ACTIONS = 'true';
	assert.deepEqual(missingPrerequisites(['cargo']), []);
	assert.deepEqual(started, []);
	process.env.GITHUB_ACTIONS = 'false';
	const cargo = [{ name: 'cargo', why: 'no working cargo on PATH' }];
	assert.deepEqual(missingPrerequisites(['cargo', 'go']), cargo);
	assert.deepEqual(missingPrerequisites(['go', 'cargo']), cargo);
	assert.equal(started.length, 2);
	let calls = 0;
	const probes = { cargo: () => (calls++, null) };
	assert.deepEqual(missingPrerequisites(['cargo'], { probes }), []);
	missingPrerequisites(['cargo'], { probes });
	assert.equal(calls, 2, 'the probes of a test are never remembered');
	assert.deepEqual(missingPrerequisites(['cargo']), cargo);
});
