// tools/test/lib/ci-local-host-cases.cjs

/**
 * ==============================================================================
 * MODULE: Local CI Host Cases
 * DESCRIPTION:
 * What a job of `npm run ci:local` finds around its steps, for test-ci-local.cjs:
 * its container, its checkout, its artifacts and the image of the runner. A
 * planted `docker` stands for Docker's.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { ACTIONS } = require('../../ci/local/actions.cjs');
const { selectedFiles, storeArtifact, storedArtifacts } = require('../../ci/local/artifacts.cjs');
const { openBox } = require('../../ci/local/job-box.cjs');
const { CACHE, isOtherRow, jobFolder } = require('../../ci/local/run.cjs');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');

function artifacts(work) {
	const job = path.join(work, 'files');
	for (const file of ['a/one.log', 'a/two.txt', 'a/.hidden', 'b/three.log']) {
		fs.mkdirSync(path.dirname(path.join(job, file)), { recursive: true });
		fs.writeFileSync(path.join(job, file), file);
	}
	const where = { cwd: job, home: work, withHidden: false };
	const seen = (folder) => (fs.existsSync(folder) ? folder : null);
	const names = (patterns, more = {}) =>
		selectedFiles(patterns, { ...where, ...more }, seen).map(({ name }) => name);
	assert.deepEqual(names('a/one.log'), ['one.log']);
	assert.deepEqual(names('a/'), ['one.log', 'two.txt']);
	assert.deepEqual(names('a/', { withHidden: true }), ['.hidden', 'one.log', 'two.txt']);
	assert.deepEqual(names('a/*.log'), ['one.log']);
	assert.deepEqual(names('a/\n!a/two.txt'), ['one.log']);
	assert.deepEqual(names('a/one.log\nb/three.log'), ['a/one.log', 'b/three.log']);
	assert.deepEqual(names('missing/'), []);
	const store = path.join(work, 'shelf');
	const put = (by) => storeArtifact(store, 'n/1', selectedFiles('a/', where, seen), by);
	put({ owner: 'first', mayReplace: false });
	put({ owner: 'first', mayReplace: false });
	assert.throws(() => put({ owner: 'second', mayReplace: false }), /already exists/);
	put({ owner: 'second', mayReplace: true });
	assert.deepEqual(
		storedArtifacts(store, { pattern: 'n*/*' }).map(({ name }) => name),
		['n/1']
	);
	assert.throws(() => storedArtifacts(store, { name: 'other' }), /not found/);
}

/** The longest path Linux takes for a socket: sun_path, less its last byte. */
const SOCKET_PATH_LENGTH = 107;

/** Runs a check with a planted `docker`, on a host without an authority of its own. */
function withDocker(folder, script, check) {
	fs.mkdirSync(folder);
	fs.writeFileSync(path.join(folder, 'docker'), `#!/bin/sh\n${script}`, { mode: 0o755 });
	const kept = { PATH: process.env.PATH, authority: process.env.NODE_EXTRA_CA_CERTS };
	process.env.PATH = `${folder}${path.delimiter}${kept.PATH}`;
	delete process.env.NODE_EXTRA_CA_CERTS;
	try {
		check();
	} finally {
		process.env.PATH = kept.PATH;
		if (kept.authority) process.env.NODE_EXTRA_CA_CERTS = kept.authority;
	}
}

/** Starts the container of a planted job. */
const boxIn = (folder, container = null) =>
	openBox({ id: 'j', run: 'r', runner: 'ubuntu-latest', container, folder, mounts: [] });

/**
 * A hosted machine has a system bus, which Flatpak asks before it installs anything; the
 * image a job names for itself has none on GitHub either. A planted `docker` notes the calls.
 */
function systemBus(work) {
	const calls = path.join(work, 'docker-calls');
	const busesOf = (container) => {
		fs.writeFileSync(calls, '');
		boxIn(path.join(work, 'boxed'), container);
		return fs.readFileSync(calls, 'utf8').match(/^exec -u root .*dbus-daemon --system/gm) ?? [];
	};
	const script = `printf '%s\\n' "$*" >> '${calls}'\necho ergopti\n`;
	withDocker(path.join(work, 'planted'), script, () => {
		assert.equal(busesOf(null).length, 1);
		assert.equal(busesOf('debian:13').length, 0);
		// Its account has the private folder a login makes, which the daemon asks for.
		const runtime = boxIn(path.join(work, 'boxed')).runtime;
		assert.match(runtime, /^\/run\/user\/\d+$/);
		assert.match(fs.readFileSync(calls, 'utf8'), new RegExp(`install .*--mode=700.* ${runtime}\n`));
		assert.equal(boxIn(path.join(work, 'boxed'), 'debian:13').runtime, null);
	});
}

/** A container a step started ends with its job, as on the machine GitHub throws away. */
function strayContainers(work) {
	const calls = path.join(work, 'stray-calls');
	const folder = path.join(work, 'strays');
	const script = `printf '%s\\n' "$*" >> '${calls}'
case "$1" in
	ps) echo inside; echo beside ;;
	inspect) echo 'inside ["${folder}/work"]'; echo 'beside ["${folder}-other/work"]' ;;
	*) echo ergopti ;;
esac
`;
	withDocker(path.join(work, 'planted-strays'), script, () => {
		boxIn(folder).stop();
		const removed = fs.readFileSync(calls, 'utf8').match(/^rm --force --volumes \w+$/gm);
		assert.deepEqual(removed, ['rm --force --volumes inside']);
	});
}

/** Whatever history a job asks for, it tests the commit of the run and no branch of the remote. */
async function checkout(work) {
	const remote = path.join(work, 'owner', 'remote');
	const git = (cwd, ...args) => {
		const { status, stdout, stderr } = spawnSync(
			'git',
			['-c', 'user.name=ci', '-c', 'user.email=ci@localhost', ...args],
			{ cwd, encoding: 'utf8', env: isolatedGitEnv() }
		);
		assert.equal(status, 0, stderr);
		return stdout.trim();
	};
	fs.mkdirSync(remote, { recursive: true });
	git(remote, 'init', '--quiet', '--initial-branch=a-branch');
	git(remote, 'config', 'uploadpack.allowAnySHA1InWant', 'true');
	git(remote, 'commit', '--quiet', '--allow-empty', '-m', 'under test');
	const sha = git(remote, 'rev-parse', 'HEAD');
	git(remote, 'commit', '--quiet', '--allow-empty', '-m', 'the branch went on');
	for (const depth of [0, 1]) {
		const workspace = path.join(work, `checkout-${depth}`);
		await ACTIONS['actions/checkout'](
			{
				workspace,
				contexts: { github: { sha, server_url: `file://${work}`, repository: 'owner/remote' } },
				run: async ([command, ...args]) => {
					const { status, stderr } = spawnSync(command, args, { encoding: 'utf8' });
					assert.equal(status, 0, stderr);
				}
			},
			{ 'fetch-depth': depth }
		);
		assert.equal(git(workspace, 'rev-parse', 'HEAD'), sha, `fetch-depth ${depth}`);
	}
}

/**
 * Below node_modules Node refuses TypeScript and the tools skip every file as installed;
 * below a repository the Linux installer refuses a source checkout.
 */
function workFolders() {
	assert.ok(!CACHE.split(path.sep).includes('node_modules'), CACHE);
	assert.ok(path.relative(repoPaths.REPO_ROOT, CACHE).startsWith('..'), CACHE);
	// Chrome opens this socket in the temporary folder of a job.
	const run = '0123456789ab-complete';
	const temporary = path.join(jobFolder(run, 'core_shared-validation_12'), 'temp');
	const socket = path.join(temporary, 'com.google.Chrome.AbCdEf', 'SingletonSocket');
	assert.ok(socket.length <= SOCKET_PATH_LENGTH, socket);
	assert.notEqual(jobFolder(run, 'a'), jobFolder(run, 'b'));
}

/** What the hosted runner has and a job uses without installing it. */
function runnerTools() {
	const image = fs.readFileSync(
		path.join(
			path.dirname(require.resolve('../../ci/local/job-box.cjs')),
			'runner-image',
			'ubuntu.dockerfile'
		),
		'utf8'
	);
	const installed = image.match(/apt-get install([\s\S]*?)&& rm/)[1].split(/\s+/);
	// libxkbcommon0: the hosted runner carries it, and the unit tests load it without installing it.
	for (const name of ['cargo', 'gh', 'libxkbcommon0'])
		assert.ok(installed.includes(name), `the image of the runner has no ${name}`);
	assert.match(image, /^RUN .*\/usr\/bin\/pwsh/m, 'the image of the runner has no PowerShell');
	assert.match(image, /google-chrome-stable/, 'the image of the runner has no browser');
	assert.match(image, /owner=runner .*~runner\/\.cache/, 'only root writes to .cache');
}

/** One row of a matrix can be asked for alone, with every row of what it needs. */
function oneRow() {
	const asked = { only: /^linux\/install/, row: /Flatpak/ };
	const row = (id, title) => isOtherRow(asked, { id, title });
	assert.equal(row('linux/install-linux/3', 'Linux / Install (Debian)'), true);
	assert.equal(row('linux/install-linux/4', 'Linux / Install (Flatpak)'), false);
	assert.equal(row('linux/build-linux/1', 'Linux / Build (1)'), false, 'it is needed');
	assert.equal(row('linux/install-all', 'Linux / Install'), false, 'it has no rows');
	const every = { only: /^linux/, row: null };
	assert.equal(isOtherRow(every, { id: 'linux/install-linux/3', title: 'Debian' }), false);
}

/**
 * Runs every case.
 * @param {string} work An empty folder.
 */
async function hostCases(work) {
	oneRow();
	runnerTools();
	workFolders();
	await checkout(work);
	if (fs.existsSync('/var/run/docker.sock')) {
		systemBus(work);
		strayContainers(work);
	}
	artifacts(work);
}

module.exports = { hostCases };
