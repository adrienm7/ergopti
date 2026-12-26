// tools/test/mutation/tools/dev/backport-mount-edits.test.js

/**
 * ==============================================================================
 * MODULE: Mount Edit Back-port Tests
 * DESCRIPTION:
 * The three-way merge, the home of an added file, the plan, its application and
 * the command line, on an in-memory repository with a fake git.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { mountWorld, ROOT } from '../lib/mount-world.js';

const MAX = 256 * 1024 * 1024;
const api = (options) => mountWorld(options).load().exports;
const buf = (text) => Buffer.from(text);
const GENERATED = 'a generated copy: change the generator instead';

test('a package file the mount never diverged from takes the new text directly', () => {
	const world = mountWorld();
	const theirs = buf('new');
	assert.equal(world.load().exports.merge(buf('same'), buf('same'), theirs), theirs);
	assert.deepEqual(world.calls, []);
	assert.deepEqual(world.journal, []);
});

test('otherwise git merges three numbered files in a temporary folder, then removes it', () => {
	const seen = [];
	const world = mountWorld({
		merge: (texts) => {
			seen.push(texts);
			return { status: 0, stdout: buf('out') };
		}
	});
	const { merge } = world.load().exports;
	assert.equal(merge(buf('ours'), buf('base'), buf('theirs')).toString(), 'out');
	assert.deepEqual(seen, [['ours', 'base', 'theirs']]);
	assert.deepEqual(world.calls, [
		['git', ['merge-file', '-p', '/tmp/m1/0', '/tmp/m1/1', '/tmp/m1/2'], { maxBuffer: MAX }]
	]);
	assert.deepEqual(world.journal[0], ['mkdtemp', '/tmp/mount-backport-']);
	assert.deepEqual(world.journal.at(-1), ['rm', '/tmp/m1', { recursive: true, force: true }]);
});

test('a conflict gives null and a git that cannot run throws, the folder removed', () => {
	const conflict = mountWorld({ merge: () => ({ status: 1, stdout: buf('<<<') }) });
	assert.equal(conflict.load().exports.merge(buf('a'), buf('b'), buf('c')), null);
	const broken = mountWorld({ merge: () => ({ error: new Error('no git') }) });
	const { merge } = broken.load().exports;
	assert.throws(() => merge(buf('a'), buf('b'), buf('c')), { message: 'no git' });
	assert.equal(broken.journal.at(-1)[0], 'rm');
});

const mount = (to, from, generated = false) => ({ to, from, generated });

test('an added file goes to the only source of the deepest mount holding it', () => {
	const { homeOf } = api();
	const mounts = [mount('mnt', ['p']), mount('mnt/deep', ['q/r'])];
	assert.deepEqual(homeOf('mnt/a/x.js', mounts, []), { source: 'p/a/x.js' });
	assert.deepEqual(homeOf('mnt/deep/x.js', mounts, []), { source: 'q/r/x.js' });
	assert.deepEqual(homeOf('mnt/deep/x.js', [...mounts].reverse(), []), { source: 'q/r/x.js' });
	assert.equal(homeOf('mntx/x.js', mounts, []), null);
	assert.equal(homeOf('mnt', mounts, []), null);
	assert.deepEqual(homeOf('g/x', [mount('g', ['p'], true)], []), { problem: GENERATED });
});

test('merged sources are told apart by neighbours of the same folder and extension', () => {
	const { homeOf } = api();
	const mounts = [mount('mnt', ['one', 'two'])];
	const several = { problem: 'a new file with several possible homes (one, two)' };
	const pairs = [
		{ mount: 'mnt/a/k.js', source: 'two/a/k.js' },
		{ mount: 'mnt/a/k.lua', source: 'one/a/k.lua' },
		{ mount: 'mnt/r.js', source: 'one/r.js' },
		{ mount: 'mnt/b/s.js', source: 'onex/b/s.js' }
	];
	assert.deepEqual(homeOf('mnt/a/new.js', mounts, pairs), { source: 'two/a/new.js' });
	assert.deepEqual(homeOf('mnt/a/new.lua', mounts, pairs), { source: 'one/a/new.lua' });
	// No neighbour in its folder: the folder above decides.
	assert.deepEqual(homeOf('mnt/c/d/new.js', mounts, pairs), { source: 'one/c/d/new.js' });
	assert.deepEqual(homeOf('mnt/b/new.js', mounts, pairs), { source: 'one/b/new.js' });
	assert.deepEqual(homeOf('mnt/new.py', mounts, pairs), several);
	const both = [...pairs, { mount: 'mnt/a/l.js', source: 'one/a/l.js' }];
	assert.deepEqual(homeOf('mnt/a/new.js', mounts, both), several);
});

const MOUNTS = [mount('mnt', ['p'])];
const pair = (name) => ({ mount: `mnt/${name}`, source: `p/${name}` });

/** Plans one mount file from its three texts (undefined: absent). */
function planOne({ old, now, packaged, known = true, ...rest }) {
	const work = {};
	const base = {};
	if (now !== undefined) work['mnt/f'] = now;
	if (packaged !== undefined) work['p/f'] = packaged;
	if (old !== undefined) base['mnt/f'] = old;
	const world = mountWorld({
		work,
		base,
		pairs: known ? [pair('f')] : [],
		changed: ['mnt/f'],
		...rest
	});
	const { changes, problems } = world.load().exports.plan(ROOT, 'BASE', MOUNTS);
	return {
		changes: changes.map((c) => [c.mount, c.source, c.bytes && c.bytes.toString()]),
		problems,
		world
	};
}

test('each state of a mount file asks the right write of its package file', () => {
	const writes = (bytes) => [['mnt/f', 'p/f', bytes]];
	for (const [name, texts, changes, problems = []] of [
		['added', { now: 'n' }, writes('n')],
		['edited', { old: 'o', now: 'n', packaged: 'o' }, writes('n')],
		['already carried', { old: 'o', now: 'n', packaged: 'n' }, []],
		['merged', { old: 'o', now: 'n', packaged: 'p' }, writes('merged')],
		['merge changes nothing', { old: 'o', now: 'n', packaged: 'merged' }, []],
		['deleted', { old: 'o', packaged: 'o' }, writes(null)],
		['deleted, new to the mount', { packaged: 'p' }, writes(null)],
		['deleted on both sides', { old: 'o' }, []],
		['deleted but edited', { old: 'o', packaged: 'p' }, [], ['deleted, but p/f changed meanwhile']]
	]) {
		const run = planOne(texts);
		assert.deepEqual(run.changes, changes, name);
		assert.deepEqual(
			run.problems,
			problems.map((p) => `mnt/f: ${p}`),
			name
		);
	}
});

test('a conflict is named and a file with no base merges over nothing', () => {
	const conflict = planOne({
		old: 'o',
		now: 'n',
		packaged: 'p',
		merge: () => ({ status: 1 })
	});
	assert.deepEqual(conflict.problems, ['mnt/f: conflicts with p/f']);
	const seen = [];
	planOne({
		now: 'n',
		packaged: 'p',
		merge: (texts) => {
			seen.push(texts);
			return { status: 0, stdout: buf('x') };
		}
	});
	assert.deepEqual(seen, [['p', '', 'n']]);
});

test('the base blob and the changed names are read from git in the repository', () => {
	const { world } = planOne({ old: 'o', now: 'n', packaged: 'o' });
	const where = { cwd: ROOT, maxBuffer: MAX };
	// A refusal of these two is told with git's own message: in English everywhere.
	const told = { ...where, env: { ...world.process.env, LC_ALL: 'C' } };
	assert.deepEqual(world.calls, [
		['git', ['diff', '--no-renames', '--name-only', 'BASE', '-z', '--', 'mnt'], told],
		['git', ['ls-files', '--others', '--exclude-standard', '-z', '--', 'mnt'], told],
		['git', ['cat-file', 'blob', 'BASE:mnt/f'], where]
	]);
});

test('a failing git names its command and message', () => {
	const failed = (args) =>
		args[0] === 'diff' && { status: 1, stderr: buf(' bad revision \n'), stdout: buf('') };
	assert.throws(() => planOne({ answers: failed }), {
		message: 'git diff failed: bad revision'
	});
	const absent = (args) => args[0] === 'ls-files' && { error: new Error('ENOENT git') };
	assert.throws(() => planOne({ answers: absent }), { message: 'ENOENT git' });
});

test('changed and untracked files are planned once each, in path order', () => {
	const world = mountWorld({
		work: { 'mnt/b': '2', 'mnt/a': '1', 'mnt/c': '3' },
		pairs: [],
		changed: ['mnt/c', 'mnt/a'],
		untracked: ['mnt/b', 'mnt/a']
	});
	const { changes } = world.load().exports.plan(ROOT, 'B', MOUNTS);
	assert.deepEqual(
		changes.map((c) => c.source),
		['p/a', 'p/b', 'p/c']
	);
});

test('unmounted, vanished, homeless and generated files are handled by name', () => {
	const made = { ...mount('g', ['q'], true), files: [{ mount: 'g/x', source: 'q/x' }] };
	const mounts = [mount('mnt', ['one', 'two']), made];
	const world = mountWorld({
		work: { 'elsewhere/e': '1', 'mnt/n.js': '2', 'g/x': '3', 'g/new': '4' },
		pairs: [{ mount: 'g/x', source: 'q/x' }],
		changed: ['elsewhere/e', 'gone/g', 'mnt/gone.js', 'mnt/n.js', 'g/x', 'g/new']
	});
	const run = world.load().exports.plan(ROOT, 'B', mounts);
	assert.deepEqual(run.changes, []);
	assert.deepEqual(run.problems, [
		`g/new: ${GENERATED}`,
		`g/x: ${GENERATED}`,
		'mnt/n.js: a new file with several possible homes (one, two)'
	]);
});

test('applying writes, deletes, copies the mode, then refreshes the mounts', () => {
	const world = mountWorld();
	const bytes = buf('n');
	world.load().exports.apply(
		ROOT,
		[
			{ mount: 'mnt/d', source: 'p/d', bytes: null },
			{ mount: 'mnt/w', source: 'p/s/w', bytes }
		],
		MOUNTS
	);
	assert.deepEqual(world.journal, [
		['rm', `${ROOT}/p/d`, undefined],
		['mkdir', `${ROOT}/p/s`, { recursive: true }],
		['write', `${ROOT}/p/s/w`, 'n'],
		['chmod', `${ROOT}/p/s/w`, `mode of ${ROOT}/mnt/w`],
		['mounts', ROOT, MOUNTS]
	]);
});

/** Runs the command line on one added file and one deleted one. */
function command(argv, extra = {}) {
	const world = mountWorld({
		argv,
		main: true,
		mounts: MOUNTS,
		work: { 'mnt/a': '1', 'p/b': '2' },
		base: { 'mnt/b': '2' },
		pairs: [pair('b')],
		changed: ['mnt/a', 'mnt/b'],
		...extra
	});
	world.load();
	return { world, code: world.process.exitCode, lines: world.console.lines };
}

const LISTED = [
	['log', '  write p/a'],
	['log', '  delete p/b']
];

test('the command carries the edits from HEAD^ by default', () => {
	const run = command([]);
	assert.equal(run.code, 0);
	assert.deepEqual(run.lines, [...LISTED, ['log', 'mount edits: 2 package file(s) updated']]);
	assert.equal(run.world.calls[0][1][3], 'HEAD^');
	assert.equal(run.world.journal.at(-1)[0], 'mounts');
});

test('--check writes nothing and fails when a package file misses an edit', () => {
	const run = command(['--check', '--base=abc']);
	assert.equal(run.code, 1);
	assert.equal(run.world.calls[0][1][3], 'abc');
	assert.deepEqual(run.lines, [
		...LISTED,
		['error', '2 package file(s) miss an edit made in their mount.']
	]);
	assert.deepEqual(run.world.journal, []);
	const clean = command(['--check'], { changed: [] });
	assert.equal(clean.code, 0);
	assert.deepEqual(clean.lines, [['log', 'mount edits: 0 package file(s) to write']]);
	assert.deepEqual(clean.world.journal, []);
});

test('problems stop the command before any write', () => {
	const run = command([], { mounts: [mount('mnt', ['p'], true)] });
	assert.equal(run.code, 1);
	assert.equal(
		run.lines.at(-1)[1].endsWith('mount edit(s) need a hand; nothing was written.'),
		true
	);
	assert.equal(run.lines[0][1], `  mnt/a: ${GENERATED}`);
	assert.deepEqual(run.world.journal, []);
});

test('an unknown or empty argument exits 2 with its reason', () => {
	for (const argument of ['--nope', '--base=', 'x--base=a']) {
		const run = command([argument]);
		assert.equal(run.code, 2);
		assert.deepEqual(run.lines, [['error', `backport-mount-edits: unknown argument ${argument}`]]);
	}
	const idle = mountWorld({ argv: ['--nope'] });
	idle.load();
	assert.equal(idle.process.exitCode, undefined);
});
