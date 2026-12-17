// tools/test/test-pre-push-hook.cjs

/**
 * ==============================================================================
 * MODULE: Pre-Push Hook Verdict Test
 * DESCRIPTION:
 * Runs the real .husky/pre-push against a stand-in npm and proves that only a
 * verify-change pass lets a push through.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-17 agents killed a long pre-push run and the push went ahead. The
 * hook now traps INT, TERM and HUP, stops at once when verify-change reports an
 * interrupted gate (exit 130) or dies by a signal, and exits non-zero in every
 * such case, which makes git abort the push.
 *
 * ISOLATION:
 * The hook runs in a private temporary repository with every GIT_* variable
 * removed, so it can never read or write the checkout's own configuration.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/git-bash.cjs');

const ROOT = path.dirname(require('../lib/repo-paths.cjs').abs('tools'));
const HOOK = path.join(ROOT, '.husky', 'pre-push');
// How long the stand-in npm waits in the kill case before giving up itself.
const HANG_SECONDS = 8;
// How long the kill case may wait for the stand-in to start.
const START_TIMEOUT_MS = 15000;

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-pre-push-'));

/**
 * The environment of every child: no GIT_* variable from a calling hook, the
 * stand-in npm first on PATH, and the scenario it must play.
 * @param {string} mode Stand-in behaviour.
 * @returns {object} Environment.
 */
function childEnv(mode) {
	const env = Object.fromEntries(
		Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_'))
	);
	const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH';
	env[pathKey] = `${path.join(work, 'bin')}${path.delimiter}${env[pathKey] || ''}`;
	env.FAKE_NPM_MODE = mode;
	env.FAKE_NPM_LOG = bashPath(path.join(work, 'npm.log'));
	env.FAKE_NPM_STARTED = bashPath(path.join(work, 'npm.started'));
	return env;
}

/**
 * Runs git in the private repository.
 * @param {string[]} args Git arguments.
 * @returns {string} Trimmed stdout.
 */
function git(args) {
	const result = spawnSync('git', ['-C', path.join(work, 'repo'), ...args], {
		encoding: 'utf8',
		env: childEnv('pass')
	});
	assert.equal(result.status, 0, `git ${args.join(' ')} failed: ${result.stderr}`);
	return result.stdout.trim();
}

/**
 * Builds the private repository, the hook copy and the stand-in npm.
 * @returns {{base: string, head: string}} The pushed range.
 */
function prepare() {
	fs.mkdirSync(path.join(work, 'repo'));
	fs.mkdirSync(path.join(work, 'hooks', '_'), { recursive: true });
	fs.mkdirSync(path.join(work, 'bin'));
	git(['init', '-q']);
	const identity = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];
	git([...identity, 'commit', '-q', '--allow-empty', '-m', 'base']);
	const base = git(['rev-parse', 'HEAD']);
	git([...identity, 'commit', '-q', '--allow-empty', '-m', 'head']);
	const head = git(['rev-parse', 'HEAD']);
	fs.copyFileSync(HOOK, path.join(work, 'hooks', 'pre-push'));
	// husky.sh only re-runs the hook under sh -e; the test does that itself.
	fs.writeFileSync(path.join(work, 'hooks', '_', 'husky.sh'), '');
	fs.writeFileSync(
		path.join(work, 'bin', 'npm'),
		[
			'#!/bin/sh',
			'echo "$*" >> "$FAKE_NPM_LOG"',
			'case "$FAKE_NPM_MODE" in',
			'pass) exit 0 ;;',
			'fail) exit 1 ;;',
			'interrupted) exit 130 ;;',
			'signal) kill -TERM $$; sleep 5; exit 0 ;;',
			`hang) : > "$FAKE_NPM_STARTED"; sleep ${HANG_SECONDS}; exit 0 ;;`,
			'esac',
			'exit 99',
			''
		].join('\n'),
		{ mode: 0o755 }
	);
	return { base, head };
}

/**
 * The arguments that run the hook copy the way husky does (sh -e).
 * @returns {string[]} bash arguments.
 */
function hookArgs() {
	return [
		'-e',
		bashPath(path.join(work, 'hooks', 'pre-push')),
		'origin',
		'https://example.invalid'
	];
}

/**
 * Runs the hook to completion with one pushed ref on stdin.
 * @param {string} mode Stand-in behaviour.
 * @param {string} input Ref lines.
 * @returns {object} spawnSync result.
 */
function runHook(mode, input) {
	fs.rmSync(path.join(work, 'npm.log'), { force: true });
	return spawnSync(bashExecutable(), hookArgs(), {
		cwd: path.join(work, 'repo'),
		encoding: 'utf8',
		input,
		env: childEnv(mode),
		timeout: 60000
	});
}

/**
 * Kills the hook while verify-change runs and returns its outcome.
 * @param {string} input Ref lines.
 * @returns {Promise<{code: number|null, signal: string|null, stderr: string}>}
 */
function killHookMidRun(input) {
	fs.rmSync(path.join(work, 'npm.started'), { force: true });
	return new Promise((resolve, reject) => {
		const child = spawn(bashExecutable(), hookArgs(), {
			cwd: path.join(work, 'repo'),
			env: childEnv('hang'),
			stdio: ['pipe', 'ignore', 'pipe']
		});
		let stderr = '';
		child.stderr.on('data', (chunk) => (stderr += chunk));
		child.on('error', reject);
		child.on('close', (code, signal) => resolve({ code, signal, stderr }));
		child.stdin.end(input);
		const deadline = Date.now() + START_TIMEOUT_MS;
		const poll = setInterval(() => {
			if (fs.existsSync(path.join(work, 'npm.started'))) {
				clearInterval(poll);
				child.kill('SIGTERM');
			} else if (Date.now() > deadline) {
				clearInterval(poll);
				child.kill('SIGKILL');
				reject(new Error('the stand-in npm never started'));
			}
		}, 100);
	});
}

async function main() {
	const { base, head } = prepare();
	const input = `refs/heads/dev ${head} refs/heads/dev ${base}\n`;

	const pass = runHook('pass', input);
	assert.equal(pass.status, 0, `a passing verify-change lets the push through: ${pass.stderr}`);
	assert.equal(
		fs.readFileSync(path.join(work, 'npm.log'), 'utf8').trim(),
		`run --silent verify -- --range=${base}..${head}`,
		'the hook verifies exactly the pushed range'
	);
	assert.match(pass.stderr, /verification took \d+ s/, 'the hook reports its elapsed time');

	const fail = runHook('fail', input);
	assert.equal(fail.status, 1, 'a failing gate refuses the push');
	assert.match(fail.stderr, /refused/);

	const interrupted = runHook('interrupted', input);
	assert.equal(
		interrupted.status,
		130,
		'an interrupted verify-change refuses the push with its status'
	);
	assert.match(interrupted.stderr, /interrupted \(exit 130\) — push aborted/);

	const signalled = runHook('signal', input);
	assert.notEqual(signalled.status, 0, 'a verify-change killed by a signal refuses the push');
	assert.match(signalled.stderr, /push aborted/);

	const killed = await killHookMidRun(input);
	assert.ok(
		killed.code !== 0 || killed.signal !== null,
		`a hook killed mid-run must not exit 0 (code ${killed.code}, signal ${killed.signal})`
	);

	const deleted = runHook('fail', `(delete) ${'0'.repeat(40)} refs/heads/old ${base}\n`);
	assert.equal(deleted.status, 0, 'a deleted remote ref pushes no commit and verifies nothing');
	console.log(
		'[OK] pre-push hook: only a verify-change pass lets a push through, an interrupted run aborts it.'
	);
}

main()
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	})
	.finally(() => fs.rmSync(work, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }));
