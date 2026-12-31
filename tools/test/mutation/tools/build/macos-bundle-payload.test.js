// tools/test/mutation/tools/build/macos-bundle-payload.test.js

/**
 * ==============================================================================
 * MODULE: macOS Bundle Staging Mutation Suite
 * DESCRIPTION:
 * Stages throwaway repositories through macos-bundle-payload.cjs:
 * tracked inventory, untracked refusal, safe directories, preserved modes and
 * times, required build outputs and the command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';

import { cli, put, refuses, require, source, temporary } from './lib/macos-release.js';

const repoPaths = require('#paths');
const { isolateProcessGitEnv } = require(
	repoPaths.abs('tools.test', 'lib', 'isolated-git-env.cjs')
);
const payload = require(source('macos/macos-bundle-payload.cjs'));

// A hook's GIT_DIR must reach neither the fixtures nor the producer's own git.
isolateProcessGitEnv();

const MANIFEST = {
	trees: [
		{ source: 'in/a', target: 'one', reason: 'r' },
		{ source: 'in/b', target: 'deep/two', reason: 'r', only: ['keep'] }
	],
	external: [
		{ target: 'built/x', owner: 'o', reason: 'r' },
		{ target: 'registry', owner: 'o', reason: 'r', root: 'resources' },
		{ target: 'optional', owner: 'o', reason: 'r', condition: 'sometimes' }
	],
	exclude: [{ group: 'docs', reason: 'r', patterns: ['**/*.md'] }]
};

/** Runs git inside the throwaway repository only. */
const git = (root, ...args) => childProcess.execFileSync('git', ['-C', root, ...args]);

/** The one repository every test copies, built on first use. */
let template = null;
process.on('exit', () => template && fs.rmSync(template, { recursive: true, force: true }));

function build() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'mutation-payload-'));
	put(path.join(root, payload.MANIFEST_REL), JSON.stringify(MANIFEST));
	for (const [file, content] of [
		['in/a/run', '#!x'],
		['in/a/sub/é f.lua', 'lua'],
		['in/a/readme.md', 'md'],
		['in/b/keep', 'k'],
		['in/b/drop', 'd']
	])
		put(path.join(root, file), content);
	git(root, 'init', '-q');
	git(root, 'add', 'in');
	return root;
}

/** A throwaway repository with an index and no commit. */
function repository(t) {
	template ??= build();
	const root = temporary(t);
	fs.cpSync(template, root, { recursive: true });
	fs.chmodSync(path.join(root, 'in/a/run'), 0o755);
	fs.chmodSync(path.join(root, 'in/a/sub/é f.lua'), 0o600);
	fs.utimesSync(path.join(root, 'in/a/run'), 1000000, 2000000);
	return root;
}

const load = (root) => payload.loadManifest(root);

test('only tracked files of the declared sources are listed', (t) => {
	const root = repository(t);
	put(path.join(root, 'in/a/untracked'), 'u');
	put(path.join(root, 'elsewhere'), 'e');
	git(root, 'add', 'elsewhere');
	assert.deepEqual(payload.trackedFiles(root, load(root)).sort(), [
		'in/a/readme.md',
		'in/a/run',
		'in/a/sub/é f.lua',
		'in/b/drop',
		'in/b/keep'
	]);
});

test('an untracked file the payload would ship stops the build', (t) => {
	const root = repository(t);
	assert.equal(payload.requireTrackedPayload(root, load(root)), undefined);
	put(path.join(root, 'in/a/new.lua'), 'n');
	put(path.join(root, 'in/a/sub/more'), 'n');
	refuses(
		() => payload.requireTrackedPayload(root, load(root)),
		'Untracked files would be left out of the bundle; git add or ignore them:\n  in/a/new.lua\n  in/a/sub/more'
	);
});

test('untracked files that are ignored, excluded or outside "only" do not', (t) => {
	const root = repository(t);
	put(path.join(root, '.gitignore'), '*.cache\n');
	put(path.join(root, 'in/a/x.cache'), 'c');
	put(path.join(root, 'in/a/notes.md'), 'n');
	put(path.join(root, 'in/b/other'), 'o');
	assert.equal(payload.requireTrackedPayload(root, load(root)), undefined);
	git(root, 'rm', '-q', '--cached', 'in/b/keep');
	refuses(
		() => payload.requireTrackedPayload(root, load(root)),
		'Untracked files would be left out of the bundle; git add or ignore them:\n  in/b/keep'
	);
});

test('staging copies the payload with modes and times', (t) => {
	const root = repository(t);
	const out = path.join(temporary(t), 'new', 'static');
	assert.equal(payload.stage(root, out), 3);
	assert.equal(fs.readFileSync(path.join(out, 'one/run'), 'utf8'), '#!x');
	assert.equal(fs.readFileSync(path.join(out, 'one/sub/é f.lua'), 'utf8'), 'lua');
	assert.equal(fs.readFileSync(path.join(out, 'deep/two/keep'), 'utf8'), 'k');
	assert.equal(fs.existsSync(path.join(out, 'one/readme.md')), false);
	assert.equal(fs.existsSync(path.join(out, 'deep/two/drop')), false);
	const run = fs.statSync(path.join(out, 'one/run'));
	assert.equal(run.mode & 0o7777, 0o755);
	assert.equal(run.mtimeMs, 2000000 * 1000);
	assert.equal(fs.statSync(path.join(out, 'one/sub/é f.lua')).mode & 0o7777, 0o600);
});

test('a destination reached through a link is resolved, one below it is refused', (t) => {
	const root = repository(t);
	const work = temporary(t);
	fs.mkdirSync(path.join(work, 'real'));
	fs.symlinkSync(path.join(work, 'real'), path.join(work, 'alias'));
	const linkedRoot = path.join(temporary(t), 'repo');
	fs.symlinkSync(root, linkedRoot);
	assert.equal(payload.stage(linkedRoot, path.join(work, 'alias')), 3);
	const trapped = path.join(work, 'trapped');
	fs.mkdirSync(trapped);
	fs.symlinkSync(path.join(work, 'real'), path.join(trapped, 'one'));
	refuses(
		() => payload.stage(root, trapped),
		`Unsafe payload directory: ${path.join(trapped, 'one')}`
	);
	const blocked = path.join(work, 'blocked');
	put(path.join(blocked, 'one'), 'file');
	refuses(
		() => payload.stage(root, blocked),
		`Unsafe payload directory: ${path.join(blocked, 'one')}`
	);
});

test('an existing destination file is never overwritten', (t) => {
	const root = repository(t);
	const out = temporary(t);
	put(path.join(out, 'one/run'), 'theirs');
	assert.throws(() => payload.stage(root, out), { code: 'EEXIST' });
	assert.equal(fs.readFileSync(path.join(out, 'one/run'), 'utf8'), 'theirs');
});

test('a destination that is not a directory is refused', (t) => {
	const root = repository(t);
	const out = temporary(t);
	const stat = fs.statSync;
	fs.statSync = (file, ...rest) =>
		file === out ? { isDirectory: () => false } : stat(file, ...rest);
	try {
		refuses(() => payload.stage(root, out), `Payload destination is not a directory: ${out}`);
	} finally {
		fs.statSync = stat;
	}
});

test('a tracked source that is no longer a regular file is refused', (t) => {
	const root = repository(t);
	fs.rmSync(path.join(root, 'in/a/run'));
	fs.symlinkSync('readme.md', path.join(root, 'in/a/run'));
	refuses(
		() => payload.stage(root, temporary(t)),
		'Payload source is not a regular file: in/a/run'
	);
});

test('only unconditional build outputs are required', (t) => {
	const root = repository(t);
	const app = temporary(t);
	const statics = path.join(app, 'Contents/Resources/apps');
	assert.deepEqual(payload.missingExternals(MANIFEST, statics), ['built/x', 'registry']);
	refuses(
		() => payload.requireExternals(root, app),
		`The bundle ${app} lacks build outputs the payload manifest requires:\n  built/x\n  registry`
	);
	put(path.join(statics, 'built/x'), 'x');
	put(path.join(statics, 'registry'), 'wrong place');
	assert.deepEqual(payload.missingExternals(MANIFEST, statics), ['registry']);
	put(path.join(app, 'Contents/Resources/registry'), 'r');
	assert.equal(payload.requireExternals(root, app), undefined);
});

// ===== Command line =====

const run = (t, ...args) => cli(t, 'macos/macos-bundle-payload.cjs', args);

test('list prints one target per line', (t) => {
	const root = repository(t);
	assert.deepEqual(run(t, 'list', root), {
		status: 0,
		stdout: 'deep/two/keep\none/run\none/sub/é f.lua\n',
		stderr: ''
	});
});

test('stage copies and reports, after refusing untracked files', (t) => {
	const root = repository(t);
	const out = path.join(temporary(t), 'static');
	assert.deepEqual(run(t, 'stage', root, out), {
		status: 0,
		stdout: '',
		stderr: `[macos-bundle-payload] staged 3 files into ${out}\n`
	});
	put(path.join(root, 'in/a/new.lua'), 'n');
	const refused = run(t, 'stage', root, path.join(temporary(t), 'again'));
	assert.notEqual(refused.status, 0);
	assert.match(refused.stderr, /Untracked files would be left out/);
});

test('require-externals checks the built application', (t) => {
	const root = repository(t);
	const app = temporary(t);
	const refused = run(t, 'require-externals', root, app);
	assert.notEqual(refused.status, 0);
	assert.match(refused.stderr, /lacks build outputs/);
	put(path.join(app, 'Contents/Resources/apps/built/x'), 'x');
	put(path.join(app, 'Contents/Resources/registry'), 'r');
	assert.deepEqual(run(t, 'require-externals', root, app), { status: 0, stdout: '', stderr: '' });
});

test('any other invocation prints the usage and exits 2', (t) => {
	const usage =
		'Usage: macos-bundle-payload.cjs stage <repo-root> <static-root> | require-externals <repo-root> <app> | list <repo-root>\n';
	for (const args of [
		[],
		['stage'],
		['stage', 'r'],
		['stage', 'r', 's', 'x'],
		['require-externals'],
		['require-externals', 'r'],
		['require-externals', 'r', 'a', 'x'],
		['list'],
		['list', 'r', 'x'],
		['other', 'r', 's']
	])
		assert.deepEqual(run(t, ...args), { status: 2, stdout: '', stderr: usage }, args.join(' '));
});

test('a listing longer than a few bytes is read whole', (t) => {
	const root = repository(t);
	const name = `in/a/${'long-name-'.repeat(12)}.lua`;
	put(path.join(root, name), 'x');
	git(root, 'add', name);
	assert.ok(payload.trackedFiles(root, load(root)).includes(name));
});
