// tools/test/mutation/tools/build/build-module-mounts.test.js

/**
 * ==============================================================================
 * MODULE: Module Mounts Tests
 * DESCRIPTION:
 * Both mount passes on a temporary tree: which files are listed (through Git or
 * by walking), which are written with their bytes and mode, which are removed,
 * every refusal, and the two command lines.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { fakeConsole, load } = require('./lib/load-source.cjs');
const { tmpTree } = require('./lib/tmp-tree.cjs');

const NAME = 'mounts/build-module-mounts.cjs';

/** A temporary tree of files, removed when the test ends. */
const tree = (t, files) => tmpTree(t, 'mounts-', files);

const read = (root, name) => fs.readFileSync(path.join(root, name), 'utf8');
const exists = (root, name) => fs.existsSync(path.join(root, name));
const mode = (root, name) => fs.statSync(path.join(root, name)).mode & 0o777;

/** Git answering that the folder is no work tree. */
const noGit = () => ({ status: 128, stdout: '' });

/** The module roots writes the loaded command made. */
const rootsWrites = [];

/**
 * Loads the module over a fake paths manifest.
 * @param {{root?: string, manifest?: object, git?: Function, main?: boolean}} [options]
 */
function mounts({ root = '/nowhere', manifest = { ids: {} }, git = noGit, main = false } = {}) {
	const log = fakeConsole();
	const calls = [];
	const loaded = load(NAME, {
		main,
		console: log,
		modules: {
			'node:child_process': {
				spawnSync: (...args) => {
					calls.push(args);
					return git(...args);
				}
			},
			'../../lib/repo-paths.cjs': {
				REPO_ROOT: root,
				manifest,
				resolveIds: (given) => given.ids
			},
			// The module roots table: what the command hands it is checked below.
			'./build-module-roots.cjs': {
				OUTPUT: 'roots.lua',
				write: (given, at) => {
					rootsWrites.push({ given, at });
					return true;
				}
			}
		}
	});
	return { api: loaded.exports, log, calls };
}

const mount = (to, from, generated = false) => ({ to, from, generated });

test('mount templates are expanded from the path ids', () => {
	const ids = { 'a.b': 'x/y', c: 'z' };
	const manifest = {
		ids,
		mounts: [
			{ to: '{a.b}/m', from: ['{c}', '{a.b}/{c}'] },
			{ to: 'plain', from: ['s'], generated: true },
			{ to: 't', from: ['s'], generated: false }
		]
	};
	const { api } = mounts({ manifest });
	const expected = [mount('x/y/m', ['z', 'x/y/z']), mount('plain', ['s'], true), mount('t', ['s'])];
	assert.deepEqual(api.mountList(), expected);
	assert.deepEqual(api.mountList(manifest), expected);
	assert.deepEqual(api.mountList({ ids }), []);
});

test('a malformed mount is refused', () => {
	const { api } = mounts();
	const list = (value) => () => api.mountList({ ids: {}, mounts: value });
	assert.throws(list({}), { message: 'mounts: must be a list.' });
	const needs = { message: 'mounts[1]: needs a "to" path and a non-empty "from" list.' };
	const good = { to: 'a', from: ['b'] };
	for (const bad of [{ from: ['b'] }, { to: 'a', from: 'b' }, { to: 'a', from: [] }])
		assert.throws(list([good, bad]), needs);
	assert.throws(list([{ ...good, generated: 'yes' }]), {
		message: 'mounts[0]: "generated" must be true or false.'
	});
	for (const id of ['nope', 'toString'])
		assert.throws(list([{ to: `{${id}}`, from: ['b'] }]), {
			message: `mounts: unknown path id "${id}".`
		});
});

test('outside Git every file is listed but dot entries, links and node_modules', (t) => {
	const root = tree(t, {
		'input/b.txt': '1',
		'input/a/deep/c.txt': '2',
		'input/.hidden': '3',
		'input/.cache/x': '4',
		'input/node_modules/x.js': '5',
		'input/a/node_modules': '6'
	});
	fs.symlinkSync('b.txt', path.join(root, 'input/link'));
	const { api, calls } = mounts({ root });
	assert.deepEqual(api.mountFiles([mount('m', ['input'])], root), [
		{ source: 'input/a/deep/c.txt', mount: 'm/a/deep/c.txt' },
		{ source: 'input/a/node_modules', mount: 'm/a/node_modules' },
		{ source: 'input/b.txt', mount: 'm/b.txt' }
	]);
	assert.deepEqual(calls, [
		[
			'git',
			['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
			{ maxBuffer: 256 * 1024 * 1024, cwd: root, encoding: 'utf8' }
		]
	]);
});

test('inside Git the listing is what Git names and the disk still holds', (t) => {
	const root = tree(t, { 'input/b': '1', 'input/a': '2', 'input/ignored': '3' });
	const git = () => ({ status: 0, stdout: 'input/b\0input/a\0input/deleted\0' });
	const { api } = mounts({ root, git });
	assert.deepEqual(api.mountFiles([mount('m', ['input'])], root), [
		{ source: 'input/a', mount: 'm/a' },
		{ source: 'input/b', mount: 'm/b' }
	]);
});

test('sources merge into one sorted list and a file mounts at its target', (t) => {
	const root = tree(t, { 'one/z': '', 'two/a': '', 'lone.js': '', 'm2/x': '' });
	const { api } = mounts({ root });
	assert.deepEqual(
		api.mountFiles([mount('z/m', ['one', 'two']), mount('a/script.js', ['lone.js'])], root),
		[
			{ source: 'lone.js', mount: 'a/script.js' },
			{ source: 'two/a', mount: 'z/m/a' },
			{ source: 'one/z', mount: 'z/m/z' }
		]
	);
	// A folder whose name only starts like a target is outside it.
	assert.equal(api.mountFiles([mount('m', ['m2'])], root).length, 1);
});

test('unusable sources are refused', (t) => {
	const root = tree(t, { 'one/a': '', 'two/a': '', f: '', g: '', 'to/sub/x': '' });
	const { api } = mounts({ root });
	const run = (list) => () => api.mountFiles(list, root);
	assert.throws(run([mount('to', ['to'])]), { message: 'mounts: source to lies inside a mount.' });
	assert.throws(run([mount('to', ['one']), mount('m', ['to/sub'])]), {
		message: 'mounts: source to/sub lies inside a mount.'
	});
	assert.throws(run([mount('m', ['gone'])]), { message: 'mounts: source gone does not exist.' });
	for (const from of [
		['f', 'g'],
		['one', 'f']
	])
		assert.throws(run([mount('m', from)]), {
			message: 'mounts: the file mount m takes exactly one source file.'
		});
	assert.throws(run([mount('m', ['one', 'two'])]), {
		message: 'mounts: m/a is copied from both one/a and two/a.'
	});
});

test('a pass takes the mounts of its own kind only', () => {
	const { api } = mounts();
	const all = [mount('a', ['x']), mount('b', ['y'], true)];
	assert.deepEqual(api.passMounts(all, 'sources'), [all[0]]);
	assert.deepEqual(api.passMounts(all, 'generated'), [all[1]]);
	assert.throws(() => api.passMounts(all, 'all'), { message: 'mounts: unknown pass "all".' });
});

test('writing copies bytes and mode, keeps equal files and removes strays', (t) => {
	const root = tree(t, {
		'input/new.sh': 'run',
		'input/sub/same': 'same',
		'input/changed': 'new',
		'input/mode': 'm',
		'm/sub/same': 'same',
		'm/changed': 'old',
		'm/mode': 'm',
		'm/stale': 'stale',
		'm/inner/kept': 'k',
		'gen/kept': 'k'
	});
	fs.chmodSync(path.join(root, 'input/new.sh'), 0o755);
	fs.chmodSync(path.join(root, 'input/mode'), 0o700);
	fs.chmodSync(path.join(root, 'm/mode'), 0o644);
	const old = new Date(1000000000000);
	fs.utimesSync(path.join(root, 'm/sub/same'), old, old);
	const all = [mount('m', ['input']), mount('m/inner', ['gen'], true)];
	const { api } = mounts({ root });
	const result = api.writeMounts(root, all, 'sources');
	assert.deepEqual(result, {
		written: ['m/changed', 'm/mode', 'm/new.sh'],
		removed: ['m/stale']
	});
	assert.equal(read(root, 'm/new.sh'), 'run');
	assert.equal(mode(root, 'm/new.sh'), 0o755);
	assert.equal(mode(root, 'm/mode'), 0o700);
	assert.equal(read(root, 'm/changed'), 'new');
	assert.equal(fs.statSync(path.join(root, 'm/sub/same')).mtimeMs, old.getTime());
	assert.equal(exists(root, 'm/stale'), false);
	assert.equal(read(root, 'm/inner/kept'), 'k', 'a nested mount of the other pass stays');
	assert.deepEqual(api.writeMounts(root, all), { written: [], removed: [] });
});

test('strays are removed in path order, however they are listed', (t) => {
	for (const git of [
		noGit,
		// A file in conflict is listed once for each of its sides.
		() => ({ status: 0, stdout: 'm/b\0m/b\0m/a/x\0input/keep\0m/a.txt\0' })
	]) {
		const root = tree(t, { 'input/keep': '', 'm/b': '', 'm/a/x': '', 'm/a.txt': '' });
		const { api } = mounts({ root, git });
		assert.deepEqual(api.writeMounts(root, [mount('m', ['input'])]).removed, [
			'm/a.txt',
			'm/a/x',
			'm/b'
		]);
	}
});

test('a file mount owns its file only and an absent mount folder is left alone', (t) => {
	const root = tree(t, { 'one.js': '1', 'js/other.js': '2', 'empty/.keep': '' });
	const { api } = mounts({ root });
	const all = [mount('js/one.js', ['one.js']), mount('never', ['empty'])];
	assert.deepEqual(api.writeMounts(root, all), { written: ['js/one.js'], removed: [] });
	assert.equal(read(root, 'js/other.js'), '2');
	assert.equal(exists(root, 'never'), false);
	// The target of a file mount is never walked as a folder.
	assert.deepEqual(api.writeMounts(root, all), { written: [], removed: [] });
});

/** A repository with one mount of each kind, one stray in each. */
function repository(t) {
	const root = tree(t, { 'input/a': 'a', 'gen/b': 'b', 'm/old': '', 'g/old': '' });
	const manifest = {
		ids: {},
		mounts: [
			{ to: 'm', from: ['input'] },
			{ to: 'g', from: ['gen'], generated: true }
		]
	};
	return { root, manifest };
}

test('the outputs of a pass are its mount files', (t) => {
	const { root, manifest } = repository(t);
	const { api } = mounts({ root, manifest });
	assert.deepEqual(api.mountOutputs('sources'), ['m/a']);
	assert.deepEqual(api.mountOutputs('generated'), ['g/b']);
});

test('a pass reports what it wrote and removed', (t) => {
	const { root, manifest } = repository(t);
	const { api, log } = mounts({ root, manifest });
	api.runPass('generated');
	assert.deepEqual(log.logs, [
		'wrote g/b',
		'removed g/old',
		'module mounts (generated): 1 files, 1 written, 1 removed'
	]);
	assert.equal(exists(root, 'm/a'), false);
});

test('the command line runs the sources pass, loading alone runs none', (t) => {
	const { root, manifest } = repository(t);
	mounts({ root, manifest });
	assert.equal(exists(root, 'm/a'), false);
	rootsWrites.length = 0;
	const { log } = mounts({ root, manifest, main: true });
	assert.deepEqual(log.logs, [
		'wrote m/a',
		'removed m/old',
		'module mounts (sources): 1 files, 1 written, 1 removed',
		'wrote roots.lua'
	]);
	assert.equal(rootsWrites.length, 1, 'the command writes the module roots table once');
	assert.equal(rootsWrites[0].at, root, 'in the checkout the command runs on');
	assert.equal(rootsWrites[0].given.length, manifest.mounts.length, 'from every mount');
	assert.equal(exists(root, 'g/b'), false);
});

test('the second script runs the generated pass', () => {
	const passes = [];
	load('mounts/build-generated-mounts.cjs', {
		modules: { './build-module-mounts.cjs': { runPass: (pass) => passes.push(pass) } }
	});
	assert.deepEqual(passes, ['generated']);
});
