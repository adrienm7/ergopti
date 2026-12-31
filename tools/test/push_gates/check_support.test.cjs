// tools/test/push_gates/check_support.test.cjs

/** The sources a check executes, what this host can do for it, and its Git environment. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { checkSources, checkSourceText } = require('../lib/check-sources.cjs');
const { onPlatform } = require('./helpers/host.cjs');
const { plantedCheckout } = require('./helpers/planted_checkout.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const CAPABILITIES = require.resolve('../lib/host-capabilities.cjs');

test('the sources of a check are its scripts and the modules they load', (t) => {
	const reads = plantedCheckout(t, {
		't/a.cjs': "require('./lib/b'); require( '../c.cjs' ); require('node:fs'); require('./a.cjs')",
		't/lib/b.js': "require('./never.cjs')",
		'c.cjs': 'c',
		't/run.py': 'python'
	});
	const check = {
		id: 'push-gates-sources',
		args: ['--test', './t/a.cjs', 't/run.py', 't/gone.sh', 't/a.md']
	};
	const sources = [
		{
			file: 't/a.cjs',
			depth: 0,
			source: reads && fs.readFileSync(path.join(REPO_ROOT, 't/a.cjs'), 'utf8')
		},
		{ file: 't/run.py', depth: 0, source: 'python' },
		{ file: 't/gone.sh', depth: 0, source: '' },
		{ file: 't/lib/b.js', depth: 1, source: "require('./never.cjs')" },
		{ file: 'c.cjs', depth: 1, source: 'c' }
	];
	assert.deepEqual(checkSources(check), sources);
	const read = reads.length;
	assert.equal(
		checkSourceText(check),
		sources.map(({ file, source }) => `\n${file}\n${source}`).join('')
	);
	assert.equal(reads.length, read, 'a check is read once');
	for (const name of ['x.js', 'x.cjs', 'x.mjs', 'x.py', 'x.sh', 'x.ps1'])
		assert.equal(checkSources({ id: `push-gates ${name}`, args: [name] }).length, 1, name);
	assert.deepEqual(checkSources({ id: 'push-gates none', args: ['x.json', 'x.js.map'] }), []);
});

test('a pattern names the tests on the disk, without Git', () => {
	const matched = (pattern) =>
		checkSources({ id: `push-gates ${pattern}`, args: ['--test', pattern] })
			.filter(({ depth }) => depth === 0)
			.map(({ file }) => file);
	const folder = path.relative(REPO_ROOT, __dirname).replaceAll(path.sep, '/');
	const tests = fs.readdirSync(__dirname).filter((name) => name.endsWith('.test.cjs'));
	assert.deepEqual(
		matched(`${folder}/*.test.cjs`),
		tests.sort().map((name) => `${folder}/${name}`),
		'an edited test makes the record of its check old'
	);
	assert.deepEqual(matched('no_such_folder/*.cjs'), []);
});

/** The capability probes of a host, loaded anew: they remember their answer. */
function capabilities(t, { platform = 'linux', hosted = false } = {}) {
	delete require.cache[CAPABILITIES];
	onPlatform(t, platform);
	const saved = process.env.GITHUB_ACTIONS;
	process.env.GITHUB_ACTIONS = String(hosted);
	t.after(() => {
		if (saved === undefined) delete process.env.GITHUB_ACTIONS;
		else process.env.GITHUB_ACTIONS = saved;
	});
	return require(CAPABILITIES);
}
const refusing = (t, code) =>
	t.mock.method(fs, 'symlinkSync', () => {
		throw Object.assign(new Error('no link'), { code });
	});

test('only the Windows of a developer may lack something', (t) => {
	assert.equal(capabilities(t, { platform: 'win32' }).isLocalWindowsHost(), true);
	assert.equal(capabilities(t, { platform: 'win32', hosted: true }).isLocalWindowsHost(), false);
	assert.equal(capabilities(t).isLocalWindowsHost(), false);
});

test('a link is tried once, in a folder that goes', (t) => {
	const host = capabilities(t);
	const link = t.mock.method(fs, 'symlinkSync', () => {});
	const remove = t.mock.method(fs, 'rmSync');
	const log = t.mock.method(console, 'log', () => {});
	assert.equal(host.canCreateSymlinks(), true);
	assert.equal(host.canRunSymlinkCase('a case'), true);
	assert.equal(link.mock.callCount(), 1);
	const [target, at] = link.mock.calls[0].arguments;
	const [folder] = remove.mock.calls[0].arguments;
	assert.deepEqual([target, at], [path.join(folder, 'target'), path.join(folder, 'link')]);
	assert.match(path.basename(folder), /^ergopti-symlink-probe-/);
	assert.equal(path.dirname(folder), os.tmpdir());
	assert.equal(fs.existsSync(folder), false);
	assert.equal(log.mock.callCount(), 0);
});

test('a refused link is a case not executed there, and is said', (t) => {
	const host = capabilities(t, { platform: 'win32' });
	const link = refusing(t, 'EPERM');
	const log = t.mock.method(console, 'log', () => {});
	assert.equal(host.canCreateSymlinks(), false);
	assert.equal(host.canRunSymlinkCase('a case'), false);
	assert.equal(link.mock.callCount(), 1);
	assert.deepEqual(
		log.mock.calls.map((call) => call.arguments[0]),
		[
			'SKIP (not executed): a case: this Windows account lacks the symlink privilege ' +
				'(EPERM, Win32 error 1314); enable Developer Mode to run it here; ' +
				'hosted CI lanes execute it'
		]
	);
	assert.equal(host.SKIP_PREFIX, 'SKIP (not executed):');
});

test('any other refusal is an error, everywhere', (t) => {
	for (const [host, code] of [
		[{ platform: 'win32' }, 'EIO'],
		[{ platform: 'win32', hosted: true }, 'EPERM'],
		[{ platform: 'linux' }, 'EPERM']
	]) {
		const probes = capabilities(t, host);
		const link = refusing(t, code);
		assert.throws(() => probes.canCreateSymlinks(), { code });
		link.mock.restore();
	}
});
