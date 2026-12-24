// tools/test/mutation/tools/build/copy-tracked-tree.test.js

/**
 * ==============================================================================
 * MODULE: Tracked Tree Copy Tests
 * DESCRIPTION:
 * The copy on temporary trees with the Git inventory given by the test: bytes,
 * modes, times and links copied, excluded files left out, and every refusal of
 * an unsafe argument, path or destination.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { fakeProcess, load } = require('./lib/load-source.cjs');

const NAME = 'copy-tracked-tree.cjs';
const OLD = new Date(1000000000000);
const OLDER = new Date(900000000000);

/** A temporary tree of files, removed when the test ends. */
function tree(t, files = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'copy-tree-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), content);
	}
	return root;
}

const at = (root, name) => path.join(root, name);

/** Every entry below a folder, links not followed. */
function listing(folder, prefix = '') {
	return fs.readdirSync(folder, { withFileTypes: true }).flatMap((entry) => {
		const name = prefix + entry.name;
		return entry.isDirectory() ? listing(path.join(folder, entry.name), `${name}/`) : [name];
	});
}

/**
 * Runs the copy.
 * @param {string[]} argv The command-line arguments.
 * @param {{tracked?: string[], env?: object, exclusions?: object}} [options]
 */
function copy(argv, { tracked = [], env = {}, exclusions } = {}) {
	const calls = [];
	load(NAME, {
		process: fakeProcess({ argv, env }),
		modules: {
			'node:child_process': {
				execFileSync: (...args) => {
					calls.push(args);
					return tracked.map((file) => `${file}\0`).join('');
				}
			},
			...(exclusions ? { '../lib/payload-exclusions.cjs': exclusions } : {})
		}
	});
	return calls;
}

test('tracked files and links are copied with their mode and times', (t) => {
	const root = tree(t, { 'src/a.sh': 'run', 'src/d/e/b': 'bee', 'src/untracked': 'no' });
	fs.chmodSync(at(root, 'src/a.sh'), 0o750);
	fs.utimesSync(at(root, 'src/a.sh'), OLDER, OLD);
	fs.symlinkSync('a.sh', at(root, 'src/link'));
	fs.lutimesSync(at(root, 'src/link'), OLDER, OLD);
	const calls = copy([root, at(root, 'src'), at(root, 'out/deep')], {
		tracked: ['src/a.sh', 'src/d/e/b', 'src/link']
	});
	assert.deepEqual(calls, [
		['git', ['-C', root, 'ls-files', '-z', '--', 'src'], { encoding: 'utf8', maxBuffer: 16777216 }]
	]);
	assert.deepEqual(listing(at(root, 'out/deep')).sort(), ['a.sh', 'd/e/b', 'link']);
	assert.equal(fs.readFileSync(at(root, 'out/deep/d/e/b'), 'utf8'), 'bee');
	const file = fs.statSync(at(root, 'out/deep/a.sh'));
	assert.equal(file.mode & 0o777, 0o750);
	assert.equal(file.mtime.getTime(), OLD.getTime());
	assert.equal(file.atime.getTime(), OLDER.getTime());
	// Reading a link moves its access time: look at the times first.
	const link = fs.lstatSync(at(root, 'out/deep/link'));
	assert.equal(fs.readlinkSync(at(root, 'out/deep/link')), 'a.sh');
	assert.equal(link.mtime.getTime(), OLD.getTime());
	assert.equal(link.atime.getTime(), OLDER.getTime());
});

test('a nested source is asked to Git with forward slashes', (t) => {
	const root = tree(t, { 'a/b/f': '1' });
	const calls = copy([root, at(root, 'a/b'), at(root, 'out')], { tracked: ['a/b/f'] });
	assert.equal(calls[0][1].at(-1), 'a/b');
	assert.deepEqual(listing(at(root, 'out')), ['f']);
});

test('excluded files and folders are left out by whole names', (t) => {
	const files = { 'src/ab': '', 'src/abc': '', 'src/dir/x': '', 'src/dirx': '', 'src/z': '' };
	const root = tree(t, files);
	copy([root, at(root, 'src'), at(root, 'out'), '--exclude', 'ab', '--exclude', 'dir'], {
		tracked: Object.keys(files)
	});
	assert.deepEqual(listing(at(root, 'out')).sort(), ['abc', 'dirx', 'z']);
});

test('the three positional arguments are required', () => {
	const message = 'Expected repository root, source directory, and destination directory';
	for (const argv of [[], ['a'], ['a', 'b'], ['', 'b', 'c'], ['a', '', 'c']])
		assert.throws(() => copy(argv), { message });
});

test('options come in known pairs', (t) => {
	const root = tree(t, { 'src/a': '' });
	const base = [root, at(root, 'src'), at(root, 'out')];
	const invalid = { message: 'Invalid exclusion arguments' };
	for (const options of [['--exclude'], ['--exclude', ''], ['--other', 'x'], ['x', '--exclude']])
		assert.throws(() => copy([...base, ...options], { tracked: ['src/a'] }), invalid);
	for (const options of [
		['--exclude-groups', 'manifest.json'],
		['--target', 'usr']
	])
		assert.throws(() => copy([...base, ...options], { tracked: ['src/a'] }), {
			message: 'Exclusion groups need the target folder their patterns name, and only they do'
		});
	assert.equal(fs.existsSync(at(root, 'out')), false);
});

test('source and destination must lie strictly inside the repository', (t) => {
	const root = tree(t, { 'repo/src/a': '', 'repo/..odd/a': '' });
	const repo = at(root, 'repo');
	const outside = (child) => ({ message: `Copy path is not strictly inside its owner: ${child}` });
	for (const source of [repo, root, at(root, 'other')])
		assert.throws(() => copy([repo, source, at(repo, 'out')]), outside(source));
	for (const destination of [repo, root, at(root, 'other')])
		assert.throws(() => copy([repo, at(repo, 'src'), destination]), outside(destination));
	// A name that merely starts with two dots is a child.
	copy([repo, at(repo, '..odd'), at(repo, '..out')], { tracked: ['..odd/a'] });
	assert.deepEqual(listing(at(repo, '..out')), ['a']);
});

test('the trees may not overlap, though they may share a prefix', (t) => {
	const root = tree(t, { 'a/src/f': '' });
	const src = at(root, 'a/src');
	const overlap = { message: 'Source and destination trees must not overlap' };
	for (const destination of [src, at(root, 'a/src/in'), at(root, 'a')])
		assert.throws(() => copy([root, src, destination], { tracked: ['a/src/f'] }), overlap);
	copy([root, src, at(root, 'a/srcx')], { tracked: ['a/src/f'] });
	assert.deepEqual(listing(at(root, 'a/srcx')), ['f']);
	fs.mkdirSync(at(root, 'b/srcx'), { recursive: true });
	fs.writeFileSync(at(root, 'b/srcx/f'), '');
	copy([root, at(root, 'b/srcx'), at(root, 'b/src')], { tracked: ['b/srcx/f'] });
	assert.deepEqual(listing(at(root, 'b/src')), ['f']);
});

test('a build directory of the caller may own the destination', (t) => {
	const root = tree(t, { 'src/a': '' });
	const build = tree(t);
	const env = { ERGOPTI_COPY_DESTINATION_ROOT: build };
	copy([root, at(root, 'src'), at(build, 'x/y')], { tracked: ['src/a'], env });
	assert.deepEqual(listing(build), ['x/y/a']);
	const inside = at(root, 'out');
	assert.throws(() => copy([root, at(root, 'src'), inside], { tracked: ['src/a'], env }), {
		message: `Copy path is not strictly inside its owner: ${inside}`
	});
});

test('an inventory outside the source or an empty copy is refused', (t) => {
	const root = tree(t, { 'src/a': '', 'srcx/a': '' });
	const argv = [root, at(root, 'src'), at(root, 'out')];
	assert.throws(() => copy(argv, { tracked: ['srcx/a'] }), {
		message: 'Unexpected tracked path: srcx/a'
	});
	const none = { message: 'No tracked files found below src' };
	assert.throws(() => copy(argv), none);
	assert.throws(() => copy([...argv, '--exclude', 'a'], { tracked: ['src/a'] }), none);
});

test('an existing destination, even a dangling link, is never replaced', (t) => {
	for (const plant of [
		(to) => fs.writeFileSync(to, 'mine'),
		(to) => fs.symlinkSync('nowhere', to)
	]) {
		const root = tree(t, { 'src/a': 'new' });
		fs.mkdirSync(at(root, 'out'));
		plant(at(root, 'out/a'));
		assert.throws(() => copy([root, at(root, 'src'), at(root, 'out')], { tracked: ['src/a'] }), {
			message: `Copy destination already exists: ${at(root, 'out/a')}`
		});
	}
});

test('a destination directory that is a link or a file is refused', (t) => {
	const root = tree(t, { 'src/d/a': '', elsewhere: '', 'real/keep': '' });
	const run = (out) => () => copy([root, at(root, 'src'), at(root, out)], { tracked: ['src/d/a'] });
	fs.symlinkSync('real', at(root, 'linked'));
	assert.throws(run('linked'), {
		message: `Unsafe copy directory: ${at(root, 'linked')}`
	});
	assert.throws(run('elsewhere'), {
		message: `Unsafe copy directory: ${at(root, 'elsewhere')}`
	});
	assert.deepEqual(listing(at(root, 'real')), ['keep']);
});

test('a source parent replaced by a link is refused', (t) => {
	const root = tree(t, { 'other/a': 'secret' });
	fs.mkdirSync(at(root, 'src'));
	fs.symlinkSync(at(root, 'other'), at(root, 'src/d'));
	assert.throws(() => copy([root, at(root, 'src'), at(root, 'out')], { tracked: ['src/d/a'] }), {
		message: `Unsafe copy source directory: ${at(root, 'src/d')}`
	});
	assert.equal(fs.existsSync(at(root, 'out/d/a')), false);
});

test('a source parent that is a file is refused', (t) => {
	const root = tree(t, { 'src/d': 'file' });
	assert.throws(() => copy([root, at(root, 'src'), at(root, 'out')], { tracked: ['src/d/a'] }), {
		message: `Unsafe copy source directory: ${at(root, 'src/d')}`
	});
});

test('an inventory path that climbs out of its tree is refused', (t) => {
	const root = tree(t, { 'src/a': '', secret: '' });
	const run = (tracked) => () =>
		copy([root, at(root, 'src'), at(root, 'x/out')], { tracked: [tracked] });
	const outside = (child) => ({ message: `Copy path is not strictly inside its owner: ${child}` });
	// The source side leaves its tree.
	assert.throws(run('src/../secret'), outside(at(root, 'secret')));
	// The source side comes back inside, the destination side does not.
	assert.throws(run('src/y/../../src/a'), outside(at(root, 'x/src/a')));
});

test('a tracked folder is neither a file nor a link', (t) => {
	const root = tree(t, { 'src/d/a': '' });
	assert.throws(() => copy([root, at(root, 'src'), at(root, 'out')], { tracked: ['src/d'] }), {
		message: `Tracked copy source is not a file or link: ${at(root, 'src/d')}`
	});
});

test('named exclusion groups are asked about each packaged path and must be live', (t) => {
	const root = tree(t, { 'src/a': '', 'src/drop': '', 'm.json': '{"exclude":["G"]}' });
	const seen = [];
	const groups = [
		{
			id: 'g',
			matchers: [{ pattern: 'usr/drop' }, { pattern: 'usrx/no' }, { pattern: '*/any' }],
			exceptMatchers: [{ pattern: 'other/x' }, { pattern: 'usr/keep' }]
		}
	];
	const exclusions = {
		compileExclusionGroups: (declared) => {
			seen.push(['compile', declared]);
			return groups;
		},
		exclusionFor: (given, file) => {
			assert.equal(given, groups);
			seen.push(['for', file]);
			return file === 'usr/drop' ? { pattern: 'usr/drop' } : undefined;
		},
		requireLiveExclusions: (own, hits, staged) => seen.push(['live', own, [...hits], staged])
	};
	copy(
		[
			root,
			at(root, 'src'),
			at(root, 'out'),
			'--exclude-groups',
			at(root, 'm.json'),
			'--target',
			'usr'
		],
		{ tracked: ['src/a', 'src/drop'], exclusions }
	);
	assert.deepEqual(listing(at(root, 'out')), ['a']);
	assert.deepEqual(seen, [
		['compile', ['G']],
		['for', 'usr/a'],
		['for', 'usr/drop'],
		[
			'live',
			[
				{
					id: 'g',
					matchers: [{ pattern: 'usr/drop' }],
					exceptMatchers: [{ pattern: 'usr/keep' }]
				}
			],
			['usr/drop'],
			['usr/a']
		]
	]);
});

test('without exclusion groups the exclusion module is never asked', (t) => {
	const root = tree(t, { 'src/a': '' });
	const exclusions = new Proxy(
		{},
		{
			get: (_, name) => {
				throw new Error(`asked for ${String(name)}`);
			}
		}
	);
	copy([root, at(root, 'src'), at(root, 'out')], { tracked: ['src/a'], exclusions });
	assert.deepEqual(listing(at(root, 'out')), ['a']);
});
