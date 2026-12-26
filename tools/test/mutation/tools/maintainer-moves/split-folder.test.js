// tools/test/mutation/tools/maintainer-moves/split-folder.test.js

/**
 * ==============================================================================
 * MODULE: Folder Splitter Command Mutation Suite
 * DESCRIPTION:
 * split-folder.cjs run in a throwaway repository: a dry run writes nothing, an
 * applied split stages the pure renames and leaves every rewritten reference in
 * the working tree, and a refused split changes nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { fakeConsole, fakeProcess, load } from '../lib/load-source.js';
import { manifestOf, repository } from './lib/repo.js';

const SCRIPT = 'split-folder.cjs';
const UP = '..';
const RECORD = 'tools/data/check-scans.json';
const MAP = 'kit/a.cjs\tkit/one/a.cjs\nkit/gone.cjs\tkit/one/gone.cjs\n';

const FILES = {
	'kit/a.cjs': `require('${UP}/lib/u.cjs');\n`,
	'kit/b.cjs': "require('./a.cjs');\n",
	'lib/u.cjs': 'module.exports = 1;\n',
	'run.sh': 'node kit/a.cjs\nnode a.cjs\n',
	'notes.md': 'run a.cjs\n',
	[RECORD]: '{ "read": "a.cjs" }\n',
	'history/log.md': 'kit/a.cjs\n',
	'art.bin': '\0 kit/a.cjs',
	'map.tsv': MAP
};

const world = (t, files = FILES) =>
	repository(t, { files, manifest: manifestOf({ rest: { history: ['history/**'] } }) });

test('a dry run lists what a split would do and writes nothing', (t) => {
	const repo = world(t);
	const before = repo.snapshot();
	const run = repo.run(SCRIPT, ['--map', 'map.tsv']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		run.stdout,
		[
			'Dry run (add --apply to act):',
			'  1 files to move, 0 already in place',
			'Rows whose file is at neither place: 1',
			'  kit/gone.cjs',
			'  3 files with references to rewrite',
			'Added files with no single place to go: 0',
			'Names without their new folder, to read by hand: 1',
			'  run.sh:2: node a.cjs',
			''
		].join('\n')
	);
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), []);
});

test('a split stages the renames and leaves the rewrites to a second commit', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, ['--map', 'map.tsv', '--apply', '--touched', 'touched.txt']);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /^Splitting:\n/);
	assert.equal(repo.has('kit/a.cjs'), false);
	assert.equal(repo.read('kit/one/a.cjs'), `require('${UP}/${UP}/lib/u.cjs');\n`);
	assert.equal(repo.read('kit/b.cjs'), "require('./one/a.cjs');\n");
	assert.equal(repo.read('run.sh'), 'node kit/one/a.cjs\nnode a.cjs\n');
	for (const file of ['map.tsv', 'history/log.md', 'art.bin', 'notes.md'])
		assert.equal(repo.read(file), FILES[file], file);
	assert.equal(repo.read('touched.txt'), 'kit/one/a.cjs\nkit/b.cjs\nrun.sh\n');
	assert.deepEqual(repo.status(), [
		' M kit/b.cjs',
		' M run.sh',
		'?? touched.txt',
		'RM kit/a.cjs -> kit/one/a.cjs'
	]);

	// Run again with other work in the tree: nothing to move, nothing to refuse.
	repo.put({ 'late.sh': 'cat kit/a.cjs\n' });
	repo.git('add', 'late.sh');
	const again = repo.run(SCRIPT, ['--map', 'map.tsv', '--apply']);
	assert.equal(again.status, 0, again.stderr);
	assert.match(again.stdout, /^ {2}0 files to move, 1 already in place$/m);
	assert.equal(repo.read('late.sh'), 'cat kit/one/a.cjs\n');
});

/** Runs a split that must be refused and proves that nothing changed. */
function refused(t, args, message, prepare = () => {}) {
	const repo = world(t);
	prepare(repo);
	const before = repo.snapshot();
	const status = repo.status();
	const run = repo.run(SCRIPT, args);
	assert.equal(run.status, 1, run.stdout);
	assert.equal(run.stderr, message);
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), status);
}

test('a dirty source refuses the split', (t) => {
	refused(
		t,
		['--map', 'map.tsv', '--apply'],
		'split-folder: Commit or discard these changes first:\n M kit/a.cjs\n\n',
		(repo) => repo.put({ 'kit/a.cjs': 'edited\n' })
	);
});

test('a taken place refuses the split before the first file moves', (t) => {
	refused(
		t,
		['--map', 'two.tsv', '--apply'],
		'split-folder: kit/two/b.cjs already exists.\n',
		(repo) =>
			repo.put({
				'two.tsv': 'kit/a.cjs\tkit/one/a.cjs\nkit/b.cjs\tkit/two/b.cjs\n',
				'kit/two/b.cjs': 'untracked\n'
			})
	);
});

test('a command line the splitter cannot follow is refused', (t) => {
	for (const [args, message] of [
		[[], 'Give either --map or --range.'],
		[['--map', 'm', '--range', 'a..b'], 'Give either --map or --range.'],
		[['--map'], '--map needs a value.'],
		[['--touched'], '--touched needs a value.'],
		[['--mapping', 'x'], 'Unknown argument --mapping.'],
		[['map.tsv'], 'Unknown argument map.tsv.'],
		...['a', 'a..', '..b', 'a b..c', 'a..b c', '.a..b'].map((range) => [
			['--range', range],
			'--range is <base>..<tip>.'
		])
	])
		refused(t, args, `split-folder: ${message}\n`);
});

test('a range gives the map from the renames Git recorded', (t) => {
	const repo = world(t, {
		'old/a.js': 'aaaaaaaa\n',
		'old/dead.js': 'bbbbbbbb\n',
		'flat/c.js': 'cccccccc\n',
		'flat/d.js': 'dddddddd\n',
		'uses.sh': 'old/a.js old/late.js\n'
	});
	const base = repo.git('rev-parse', 'HEAD').trim();
	repo.git('checkout', '-qb', 'moved');
	repo.put({ 'new/x': '', 'flat/one/x': '', 'flat/two/x': '' });
	for (const [from, to] of [
		['old/a.js', 'new/a.js'],
		['old/dead.js', 'new/dead.js'],
		['flat/c.js', 'flat/one/c.js'],
		['flat/d.js', 'flat/two/d.js']
	])
		repo.git('mv', from, to);
	repo.git('commit', '-qm', 'move');
	const tip = repo.git('rev-parse', 'HEAD').trim();
	repo.git('rm', '-q', 'new/dead.js');
	repo.put({ 'old/late.js': 'late\n', 'flat/new.js': 'new\n' });
	repo.git('add', 'old/late.js', 'flat/new.js');
	repo.git('commit', '-qm', 'late work');

	const run = repo.run(SCRIPT, ['--range', `${base}..${tip}`, '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /^ {2}1 files to move, 3 already in place$/m);
	assert.match(run.stdout, /^Rows whose file is at neither place: 0$/m);
	assert.match(
		run.stdout,
		/^Added files with no single place to go: 1\n {2}flat\/new\.js: flat\/one, flat\/two$/m
	);
	assert.equal(repo.read('new/late.js'), 'late\n');
	assert.equal(repo.read('uses.sh'), 'new/a.js new/late.js\n');
});

/**
 * The splitter as Windows runs it: drive-letter paths, and a file system that
 * finds a file whatever its case.
 */
function onWindows(rows, argv) {
	const tracked = ['kit/a.cjs', 'map.tsv'];
	const written = {};
	const calls = [];
	const console_ = fakeConsole();
	load('tools/maintainer/split-folder.cjs', {
		console: console_,
		process: fakeProcess({ argv: ['node', 'split', ...argv] }),
		fakes: {
			'node:path': path.win32,
			'node:fs': {
				readFileSync: () => rows,
				existsSync: (file) => tracked.some((t) => file.toLowerCase().endsWith(winTail(t))),
				mkdirSync: () => {},
				writeFileSync: (file, text) => (written[file] = text)
			},
			'node:child_process': {
				spawnSync: (command, args) => (calls.push(args), { status: 0, stdout: '' })
			},
			'../lib/repo-paths.cjs': {
				REPO_ROOT: 'C:\\repo',
				manifest: { history: [] },
				ids: {},
				rel: (...parts) => parts.join('/'),
				expand: (text) => text
			},
			'../lib/host/git-paths.cjs': { gitPaths: () => tracked },
			'../lib/quality/literal-ratchet.cjs': {
				globToRegExp: () => /(?!)/,
				readText: (file) => (file === 'map.tsv' ? rows : 'x\n')
			}
		}
	});
	return { console: console_, written, calls };
}

const winTail = (file) => `\\${file.replaceAll('/', '\\')}`.toLowerCase();

test('on Windows the map given by its drive path is never rewritten', () => {
	const rows = 'kit/a.cjs\tkit/one/a.cjs\n';
	const run = onWindows(rows, ['--map', 'C:\\repo\\map.tsv', '--apply']);
	assert.deepEqual(run.console.err, []);
	assert.deepEqual(Object.keys(run.written), []);
});

test('a rename that only changes the case is not taken for a taken place', () => {
	const rows = 'kit/a.cjs\tkit/A.cjs\n';
	const run = onWindows(rows, ['--map', 'C:\\repo\\map.tsv', '--apply']);
	assert.deepEqual(run.console.err, []);
	assert.deepEqual(run.calls.at(-1), ['mv', '--', 'kit/a.cjs', 'kit/A.cjs']);
});
