// tools/test/test-fixture-git-isolation.cjs

/**
 * ==============================================================================
 * MODULE: Fixture Git Calls Never Reach the Real Repository
 * DESCRIPTION:
 * A gate started by a Git hook inherits GIT_DIR, GIT_INDEX_FILE and their
 * siblings. A fixture that ran `git init` or `git config core.hooksPath` with
 * its cwd in a temporary folder then wrote to the real repository: on
 * 2026-12-16 a pre-push run left the shared checkout with core.bare=true and
 * core.hooksPath pointing at a deleted temp folder, which broke every
 * worktree's hooks and status.
 *
 * WHAT THIS HOLDS:
 * 1. Behaviour: with GIT_DIR pointing at a sentinel repository, the isolated
 *    environment keeps a fixture's `git init` and `git config` in the fixture,
 *    and the sentinel's configuration stays byte for byte; the control without
 *    isolation proves the sentinel would change.
 * 2. Guard: every test or tool under tools/ that creates a repository with
 *    `git init` names the isolation helper, so a new fixture cannot forget it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REDIRECTING, isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

// ===== 1) The helper drops exactly the redirecting variables =====

const sample = {
	PATH: 'p',
	GIT_DIR: 'd',
	GIT_INDEX_FILE: 'i',
	GIT_AUTHOR_NAME: 'a',
	GIT_CONFIG_COUNT: '1'
};
const cleaned = isolatedGitEnv(sample);
assert.equal(cleaned.GIT_DIR, undefined, 'GIT_DIR is dropped');
assert.equal(cleaned.GIT_INDEX_FILE, undefined, 'GIT_INDEX_FILE is dropped');
assert.equal(cleaned.PATH, 'p', 'the rest of the environment is kept');
assert.equal(cleaned.GIT_AUTHOR_NAME, 'a', 'identity variables are kept');
assert.equal(cleaned.GIT_CONFIG_COUNT, '1', 'command-scope configuration is kept');
assert.equal(sample.GIT_DIR, 'd', 'the base environment is not modified');
for (const name of [
	'GIT_DIR',
	'GIT_WORK_TREE',
	'GIT_INDEX_FILE',
	'GIT_COMMON_DIR',
	'GIT_OBJECT_DIRECTORY'
])
	assert.ok(REDIRECTING.includes(name), `${name} is a redirecting variable`);

// ===== 2) A fixture under a hook's GIT_DIR stays in the fixture =====

/**
 * Runs git and fails with its output.
 * @param {string[]} args
 * @param {string} cwd
 * @param {object} env
 */
function git(args, cwd, env) {
	const result = spawnSync('git', args, { cwd, env, encoding: 'utf8' });
	assert.equal(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	return result.stdout;
}

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fixture-git-isolation-'));
try {
	const sentinel = path.join(scratch, 'sentinel');
	fs.mkdirSync(sentinel);
	git(['init', '-q'], sentinel, isolatedGitEnv());
	const sentinelConfig = path.join(sentinel, '.git', 'config');
	const before = fs.readFileSync(sentinelConfig);
	const hookEnv = { ...process.env, GIT_DIR: path.join(sentinel, '.git'), GIT_WORK_TREE: sentinel };

	/** A fixture as the tests write one: init, then a config write, cwd in the fixture. */
	const runFixture = (name, env) => {
		const fixture = path.join(scratch, name);
		fs.mkdirSync(fixture);
		git(['init', '-q'], fixture, env);
		git(['config', 'core.hooksPath', path.join(scratch, 'empty-hooks')], fixture, env);
		// The identity and signing writes the fixtures make before they commit:
		// leaked once, they gave seven dev commits the committer « Commit fixture ».
		git(['config', 'user.name', 'Commit fixture'], fixture, env);
		git(['config', 'user.email', 'fixture@example.invalid'], fixture, env);
		git(['config', 'commit.gpgSign', 'false'], fixture, env);
		return fixture;
	};

	const isolated = runFixture('isolated', isolatedGitEnv(hookEnv));
	assert.ok(
		fs.existsSync(path.join(isolated, '.git', 'config')),
		'the fixture gets its own repository'
	);
	assert.equal(
		git(['config', '--get', 'core.hooksPath'], isolated, isolatedGitEnv()).trim(),
		path.join(scratch, 'empty-hooks'),
		'the fixture config write lands in the fixture'
	);
	assert.deepEqual(
		fs.readFileSync(sentinelConfig),
		before,
		'the sentinel configuration is untouched'
	);
	/** Reads one key of the sentinel's own configuration file, '' when unset. */
	const sentinelKey = (key) =>
		spawnSync('git', ['config', '--file', sentinelConfig, '--get', key], {
			encoding: 'utf8'
		}).stdout.trim();
	for (const key of ['core.bare', 'core.hooksPath', 'user.name', 'user.email', 'commit.gpgSign'])
		assert.equal(
			sentinelKey(key),
			key === 'core.bare' ? 'false' : '',
			`the sentinel keeps its own ${key}`
		);

	// Control: the same fixture under the raw hook environment writes the sentinel.
	runFixture('leaking', hookEnv);
	assert.notDeepEqual(
		fs.readFileSync(sentinelConfig),
		before,
		'without isolation the fixture writes the sentinel: the check can fail'
	);
	assert.equal(
		sentinelKey('user.name'),
		'Commit fixture',
		'the control leak reaches the identity keys'
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// ===== 3) Every repository-creating fixture under tools/ names the helper =====

/** Files under a folder, recursively. */
function walk(dir, out = []) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (entry.name !== 'node_modules' && entry.name !== '_generated') walk(full, out);
		} else if (/\.(cjs|js|mjs)$/.test(entry.name)) out.push(full);
	}
	return out;
}

// A file that starts git and hands it an `init` argument (directly or through
// a local wrapper such as git(['init'], fixture)).
const GIT_SPAWN = /['"`]git['"`]/;
const INIT_ARG = /\[\s*['"`]init['"`]|['"`]init['"`]\s*[,\]]/;
const missing = [];
let creators = 0;
for (const file of walk(path.join(ROOT, 'tools'))) {
	const text = fs.readFileSync(file, 'utf8');
	if (!GIT_SPAWN.test(text) || !INIT_ARG.test(text)) continue;
	creators += 1;
	if (!/isolateProcessGitEnv|isolatedGitEnv/.test(text))
		missing.push(path.relative(ROOT, file).split(path.sep).join('/'));
}
assert.ok(creators >= 10, `found only ${creators} repository-creating file(s): the scan is broken`);
assert.deepEqual(
	missing,
	[],
	'a fixture that runs git init must isolate its git environment (tools/test/lib/isolated-git-env.cjs)'
);

console.log(
	`[OK] fixture git isolation: a hook's GIT_DIR never reaches a fixture; ${creators} repository-creating file(s) isolate their git calls.`
);
