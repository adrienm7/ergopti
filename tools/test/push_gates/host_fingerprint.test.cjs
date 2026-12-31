// tools/test/push_gates/host_fingerprint.test.cjs

/** What makes two runs one host for gate-evidence.cjs: its system, its user, its tools. */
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
const { evidenceName, hostFingerprint } = require('../lib/gate-evidence.cjs');

/** Folders of a PATH, each with its own modification time. */
function folders(t, ...names) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-host-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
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
	assert.equal(hostFingerprint({ HOME: 'x', Path: one }), of(one));
	assert.equal(hostFingerprint({}), of(''));
	assert.notEqual(hostFingerprint({}), of(one));
	assert.equal(hostFingerprint(), hostFingerprint(process.env));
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

test('the gates that run JS checks share their evidence', () => {
	assert.deepEqual(['js', 'cross-cutting', 'feature-js', 'hs'].map(evidenceName), [
		'js',
		'js',
		'js',
		'hs'
	]);
});
