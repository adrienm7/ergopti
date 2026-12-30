// tests/base_checkout.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: The Base Of A Change, Checked Out
 * DESCRIPTION:
 * The worktree the base runs in is complete, goes with its run, and its link to the
 * shared dependencies is never followed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');

// Before the module is loaded: it keeps the function it starts Git with.
const startProcess = childProcess.spawnSync;
let intercept = null;
childProcess.spawnSync = (command, args, options) =>
	intercept?.(command, args, options) ?? startProcess(command, args, options);
const { createBaseWorktree } = require('../src/base_checkout.cjs');
const { temporaryPrefix } = require('../src/identity.cjs');
const { onPlatform } = require('./helpers/host.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

const PLACES = { folder: path.join('.trees', 'deep'), shared: ['node_modules'] };

/** A repository with dependencies of its own, and its base worktree. */
function basedOn(t) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'base', '.gitignore': 'node_modules\n.trees\n' });
	repo.commit({ 'a.txt': 'change' });
	repo.write({ 'node_modules/shared/index.js': 'x' });
	return { repo, base };
}

test('the base is checked out beside the checkouts, with the shared dependencies', (t) => {
	const { repo, base } = basedOn(t);
	const { root, dispose } = createBaseWorktree(repo.root, base, PLACES);
	assert.equal(path.dirname(root), path.join(repo.root, PLACES.folder));
	assert.ok(path.basename(root).startsWith(temporaryPrefix('base')));
	assert.equal(fs.readFileSync(path.join(root, 'a.txt'), 'utf8'), 'base');
	assert.equal(fs.existsSync(path.join(root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(fs.lstatSync(path.join(root, 'node_modules')).isSymbolicLink(), true);
	dispose();
	assert.equal(fs.existsSync(root), false);
	assert.equal(fs.existsSync(path.join(repo.root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(repo.git('worktree', 'list').split('\n').length, 1);
});

test('a checkout without dependencies gives a base without them', (t) => {
	const { repo, base } = basedOn(t);
	fs.rmSync(path.join(repo.root, 'node_modules'), { recursive: true });
	const { root, dispose } = createBaseWorktree(repo.root, base, PLACES);
	assert.equal(fs.existsSync(path.join(root, 'node_modules')), false);
	dispose();
	assert.equal(fs.existsSync(root), false);
});

test('a base that is no commit is an error that leaves no folder', (t) => {
	const { repo } = basedOn(t);
	assert.throws(() => createBaseWorktree(repo.root, 'absent', PLACES), {
		message: /^git worktree add --detach --quiet .+ absent failed: .*invalid reference: absent/s
	});
	assert.deepEqual(fs.readdirSync(path.join(repo.root, PLACES.folder)), []);
});

test('a worktree Git took back itself leaves its own error', (t) => {
	t.after(() => (intercept = null));
	const { repo, base } = basedOn(t);
	intercept = (command, args) => {
		if (args[0] !== 'worktree') return null;
		fs.rmSync(args[4], { recursive: true });
		return { status: 128, stderr: 'no space left' };
	};
	assert.throws(() => createBaseWorktree(repo.root, base, PLACES), { message: /no space left$/ });
});

test('a Git that does not start is an error with its reason', (t) => {
	t.after(() => (intercept = null));
	intercept = () => ({ error: new Error('no git here'), status: 0, stdout: '', stderr: 'unused' });
	assert.throws(() => createBaseWorktree('.', 'dev', PLACES), {
		message: 'git rev-parse --path-format=absolute --git-common-dir failed: no git here'
	});
});

test('Git is started quietly, away from the repository a hook names', (t) => {
	t.after(() => (intercept = null));
	const options = [];
	intercept = (command, args, given) => {
		options.push(given);
		return { error: new Error('stop') };
	};
	process.env.GIT_DIR = 'elsewhere';
	try {
		assert.throws(() => createBaseWorktree('here', 'dev', PLACES));
	} finally {
		delete process.env.GIT_DIR;
	}
	const [{ cwd, windowsHide, env, maxBuffer }] = options;
	assert.deepEqual([cwd, windowsHide, env.GIT_DIR], ['here', true, undefined]);
	assert.equal(maxBuffer, 64 * 1024 * 1024);
});

test('on Windows the link is a junction, and rmdir alone removes it', (t) => {
	t.after(() => (intercept = null));
	const { repo, base } = basedOn(t);
	onPlatform(t, 'win32');
	const kinds = [];
	const link = fs.symlinkSync;
	t.mock.method(fs, 'symlinkSync', (target, at, kind) => {
		kinds.push(kind);
		link(target, at, 'dir');
	});
	const { root, dispose } = createBaseWorktree(repo.root, base, PLACES);
	assert.deepEqual(kinds, ['junction']);
	const at = path.join(root, 'node_modules');
	const commands = [];
	let isRemoved = false;
	intercept = (command, args, options) => {
		if (command !== 'cmd') return null;
		commands.push([args, options]);
		if (isRemoved) fs.unlinkSync(at);
		return { status: 0 };
	};
	assert.throws(dispose, { message: `the base dependencies link ${at} could not be removed` });
	assert.equal(fs.existsSync(root), true, 'a worktree that holds the link is never removed');
	isRemoved = true;
	dispose();
	assert.deepEqual(commands[1], [['/c', 'rmdir', at], { windowsHide: true }]);
	assert.equal(fs.existsSync(root), false);
	assert.equal(fs.existsSync(path.join(repo.root, 'node_modules', 'shared', 'index.js')), true);
});

test('elsewhere the link is one to a folder', (t) => {
	const { repo, base } = basedOn(t);
	onPlatform(t, 'linux');
	const link = t.mock.method(fs, 'symlinkSync');
	createBaseWorktree(repo.root, base, PLACES).dispose();
	assert.equal(link.mock.calls[0].arguments[2], 'dir');
});
