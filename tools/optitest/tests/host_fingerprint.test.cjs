// tests/host_fingerprint.test.cjs

/** What makes two runs one host for evidence.cjs: its system, its user, its tools. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before the module is loaded: it keeps the function it starts Git with.
const { execFileSync } = childProcess;
const started = [];
childProcess.execFileSync = (...args) => {
	started.push(args);
	return execFileSync(...args);
};
const { hostFingerprint } = require('../src/evidence.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

/** Folders of a PATH, each with its own modification time. */
function folders(t, ...names) {
	const root = temporaryFolder(t, 'host');
	return names.map((name, index) => {
		const folder = path.join(root, name);
		fs.mkdirSync(folder, { recursive: true });
		fs.utimesSync(folder, 1000 + index, 1000 + index);
		return folder;
	});
}
const of = (...list) => hostFingerprint({ PATH: list.join(path.delimiter) });

test('a tool added, a folder more or another order is another host', (t) => {
	const [one, two] = folders(t, 'one', 'two');
	const known = of(one, two);
	assert.match(known, /^[0-9a-f]{64}$/);
	assert.equal(of(one, two), known);
	assert.notEqual(of(two, one), known);
	assert.notEqual(of(one), known);
	fs.utimesSync(two, 5000, 5000);
	assert.notEqual(of(one, two), known);
});

test('a folder named twice, absent or empty in PATH changes nothing', (t) => {
	const [one, two] = folders(t, 'one', 'two');
	assert.equal(of(one, '', two, one, path.join(one, 'absent')), of(one, two));
});

test('a folder closed to this user is part of the host, and stops nothing', (t) => {
	const [one] = folders(t, 'one');
	const real = fs.statSync;
	const closed = path.join(one, 'closed');
	t.mock.method(fs, 'statSync', (file, options) => {
		if (file === closed) throw Object.assign(new Error('EACCES'), { code: 'EACCES' });
		return real(file, options);
	});
	const seen = of(one, closed);
	assert.equal(of(one, closed), seen);
	assert.notEqual(seen, of(one));
});

test('what npm and Git put before PATH is not the host', (t) => {
	const [one, bin, gyp, near] = folders(
		t,
		'one',
		'node_modules/.bin',
		'node-gyp-bin',
		'node_modules/.binary'
	);
	const git = execFileSync('git', ['--exec-path'], { encoding: 'utf8' }).trim();
	assert.equal(of(git, bin, gyp, `${bin}${path.sep}`, one), of(one));
	assert.notEqual(of(near, one), of(one));
});

test('Git is asked from a folder of no repository, without a window', () => {
	started.length = 0;
	of('');
	const [[command, args, { cwd, windowsHide }]] = started;
	assert.deepEqual([command, args, windowsHide], ['git', ['--exec-path'], true]);
	assert.equal(cwd, os.tmpdir());
});

test('PATH is read whatever its case, and an environment without one still has a host', (t) => {
	const [one] = folders(t, 'one');
	assert.equal(hostFingerprint({ OTHER: 'x', Path: one }), of(one));
	assert.equal(hostFingerprint({}), of(''));
	assert.notEqual(hostFingerprint({}), of(one));
	assert.equal(hostFingerprint(), hostFingerprint(process.env));
});

test('a variable the runtimes read, or the checks name, is part of the host', () => {
	const none = hostFingerprint({});
	for (const name of [
		...['CI', 'HOME', 'LANG', 'LANGUAGE', 'TEMP', 'TMP', 'TMPDIR', 'TZ', 'LC_ALL'],
		...['_JAVA_OPTIONS', 'JAVA_HOME', 'LUA_PATH', 'NODE_OPTIONS', 'PYTHONPATH', 'https_proxy']
	]) {
		const one = hostFingerprint({ [name]: 'one' });
		assert.notEqual(one, none, name);
		assert.notEqual(hostFingerprint({ [name]: 'two' }), one, name);
	}
	const isNamed = (name) => name === 'SHOP_TOOL';
	const named = (value) => hostFingerprint({ SHOP_TOOL: value }, isNamed);
	assert.notEqual(named('one'), named('two'));
	assert.notEqual(named('one'), none);
	assert.equal(hostFingerprint({ OTHER_TOOL: 'one' }, isNamed), none);
	assert.equal(
		hostFingerprint({ A: '1', B: '2' }, () => true),
		hostFingerprint({ B: '2', A: '1' }, () => true)
	);
});

test('what Git, npm and a shell set for one command is not the host, even named', () => {
	const none = hostFingerprint({});
	for (const name of [
		...['GIT_DIR', 'npm_config_cache', 'COLOR', 'EDITOR', 'INIT_CWD', 'NODE'],
		...['OLDPWD', 'PWD', 'SHLVL', '_']
	])
		assert.equal(
			hostFingerprint({ [name]: 'one' }, () => true),
			none,
			name
		);
	for (const name of ['PATH', 'Path'])
		assert.equal(
			hostFingerprint({ [name]: '/absent' }, () => true),
			none,
			name
		);
	for (const name of ['XGIT_DIR', 'NODES', 'xCI', 'CIx', 'MY_npm_a'])
		assert.equal(hostFingerprint({ [name]: 'one' }), none, name);
	assert.notEqual(
		hostFingerprint({ XGIT_DIR: 'one' }, () => true),
		none
	);
});

test('another user of the same machine is another host', { skip: !process.getuid }, (t) => {
	const mine = of('');
	const user = process.getuid();
	t.mock.method(process, 'getuid', () => user + 1);
	assert.notEqual(of(''), mine);
});

test('a system without user numbers has a host too', (t) => {
	const { getuid } = process;
	const mine = of('');
	process.getuid = undefined;
	t.after(() => (process.getuid = getuid));
	assert.match(of(''), /^[0-9a-f]{64}$/);
	if (getuid) assert.notEqual(of(''), mine);
});
