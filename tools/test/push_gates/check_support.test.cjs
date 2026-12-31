// tools/test/push_gates/check_support.test.cjs

/** The sources a check executes, what this host can do for it, and its Git environment. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { checkSources, checkSourceText } = require('../lib/check-sources.cjs');
const { loadInventory } = require('../lib/change-features.cjs');
const { onPlatform } = require('./helpers/host.cjs');
const { plantedCheckout } = require('./helpers/planted_checkout.cjs');
const Isolated = require('../lib/isolated-git-env.cjs');
const { rel, REPO_ROOT } = require('../../lib/repo-paths.cjs');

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

test('a check given as a pattern runs every script the pattern finds, in order', () => {
	const folder = rel('tools.test', 'push_gates');
	const args = ['--test', `${folder}/check_s*.test.cjs`, 'x/nowhere/*.test.cjs', 'x/*.json'];
	const own = checkSources({ id: 'push-gates pattern', args }).filter(({ depth }) => depth === 0);
	assert.deepEqual(
		own.map(({ file, source }) => [file, source]),
		['check_scans.test.cjs', 'check_support.test.cjs'].map((name) => [
			`${folder}/${name}`,
			fs.readFileSync(path.join(REPO_ROOT, folder, name), 'utf8')
		])
	);
});

test('a check given as a script of the package runs what the script names', (t) => {
	const scripts = {
		one: 'node ./t/a.cjs --strict && npm run --silent two',
		two: "node --test 't/b.cjs' t/c.py"
	};
	plantedCheckout(t, {
		'package.json': JSON.stringify({ scripts }),
		't/a.cjs': 'a',
		't/b.cjs': 'b',
		't/c.py': 'c'
	});
	const files = (id, args) =>
		checkSources({ id: `push-gates ${id}`, cmd: 'npm', args }).map(({ file, source }) => [
			file,
			source
		]);
	const two = [
		['t/b.cjs', 'b'],
		['t/c.py', 'c']
	];
	assert.deepEqual(files('two', ['run', 'two']), two);
	assert.deepEqual(files('one', ['run', '--silent', 'one']), [['t/a.cjs', 'a'], ...two]);
	assert.deepEqual(files('other', ['test', 'two']), []);
});

test('every check of the suite has a source, which tells the record when it changes', () => {
	const { checks } = loadInventory(REPO_ROOT);
	assert.ok(checks.length > 1000, String(checks.length));
	const isBlind = (check) =>
		!checkSources(check).some(({ source, depth }) => depth === 0 && source !== '');
	assert.deepEqual(
		checks.filter(isBlind).map(({ id }) => id),
		[]
	);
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

const REDIRECTING = [
	'GIT_DIR',
	'GIT_WORK_TREE',
	'GIT_INDEX_FILE',
	'GIT_OBJECT_DIRECTORY',
	'GIT_ALTERNATE_OBJECT_DIRECTORIES',
	'GIT_COMMON_DIR',
	'GIT_NAMESPACE',
	'GIT_PREFIX',
	'GIT_CEILING_DIRECTORIES',
	'GIT_DISCOVERY_ACROSS_FILESYSTEM',
	'GIT_QUARANTINE_PATH'
];

test('what names another repository is left out of an environment, in any case', () => {
	assert.deepEqual([...Isolated.REDIRECTING].sort(), [...REDIRECTING].sort());
	const given = { ...Object.fromEntries(REDIRECTING.map((name) => [name, 'x'])), PATH: 'p' };
	assert.deepEqual(Isolated.isolatedGitEnv(given), { PATH: 'p' });
	assert.equal(Object.keys(given).length, REDIRECTING.length + 1, 'the given one is kept');
	assert.deepEqual(Isolated.isolatedGitEnv({ git_dir: 'x', GIT_AUTHOR_NAME: 'a' }), {
		GIT_AUTHOR_NAME: 'a'
	});
	assert.equal(Isolated.isolatedGitEnv().PATH, process.env.PATH);
});

test('a process isolates itself for every child it starts, and says what it removed', () => {
	Isolated.isolateProcessGitEnv();
	process.env.GIT_DIR = 'x';
	process.env.GIT_PREFIX = 'y';
	assert.deepEqual(Isolated.isolateProcessGitEnv().sort(), ['GIT_DIR', 'GIT_PREFIX']);
	assert.equal(process.env.GIT_DIR, undefined);
	assert.ok(process.env.PATH ?? process.env.Path);
	assert.deepEqual(Isolated.isolateProcessGitEnv(), []);
});
