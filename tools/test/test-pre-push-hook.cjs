// tools/test/test-pre-push-hook.cjs

/**
 * ==============================================================================
 * MODULE: Pre-Push Hook Verdict Test
 * DESCRIPTION:
 * Runs the real .husky/pre-push against a stand-in npm and proves that only a
 * verify-change pass lets a push through, that a reused verdict runs nothing
 * or only the gates it names, and that a remote which moved during the run
 * without touching the pushed files gets the rebased commits instead.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-17 agents killed a long pre-push run and the push went ahead. The
 * hook now traps INT, TERM and HUP, stops at once when verify-change reports an
 * interrupted gate (exit 130) or dies by a signal, and exits non-zero in every
 * such case, which makes git abort the push. On 2026-12-18 pushes were refused
 * after multi-hour runs because dev moved meanwhile; the same patch then
 * re-ran every gate.
 *
 * ISOLATION:
 * The hook runs in a private temporary repository with every GIT_* variable
 * removed, so it can never read or write the checkout's own configuration.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');

const ROOT = path.dirname(require('../lib/repo-paths.cjs').abs('tools'));
const HOOK = path.join(ROOT, '.husky', 'pre-push');
// How long the stand-in npm waits in the kill case before giving up itself.
const HANG_SECONDS = 8;
// How long the kill case may wait for the stand-in to start.
const START_TIMEOUT_MS = 60000;

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-pre-push-'));

/**
 * The environment of every child: no GIT_* variable from a calling hook, the
 * stand-in npm first on PATH, and the scenario it must play.
 * @param {string} mode Stand-in behaviour.
 * @returns {object} Environment.
 */
function childEnv(mode, extra = {}) {
	const env = Object.fromEntries(
		Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_'))
	);
	const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH';
	env[pathKey] = `${path.join(work, 'bin')}${path.delimiter}${env[pathKey] || ''}`;
	env.FAKE_NPM_MODE = mode;
	env.FAKE_NPM_LOG = bashPath(path.join(work, 'npm.log'));
	env.FAKE_NPM_STARTED = bashPath(path.join(work, 'npm.started'));
	return { ...env, ...extra };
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
	git(['init', '-q', '-b', 'dev']);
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
			// The verdict planner answers what the scenario asks for.
			'if [ "$3" = verdict ]; then',
			'  case "$5" in',
			'  plan) echo "${FAKE_VERDICT:-full}"; exit 0 ;;',
			'  record) exit 0 ;;',
			'  base) [ "${FAKE_BASE:-}" = none ] && exit 1; echo "${FAKE_BASE:-$8}"; exit 0 ;;',
			'  overlap) printf "%s\\n" "${FAKE_OVERLAP:-}"; exit 0 ;;',
			'  esac',
			'  exit 98',
			'fi',
			'for arg; do case "$arg" in --verdict-out=*) printf \'{"gates":["format"]}\' > "${arg#--verdict-out=}" ;; esac; done',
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
function runHook(mode, input, extra = {}) {
	fs.rmSync(path.join(work, 'npm.log'), { force: true });
	return spawnSync(bashExecutable(), hookArgs(), {
		cwd: path.join(work, 'repo'),
		encoding: 'utf8',
		input,
		env: childEnv(mode, extra),
		timeout: HANG_BOUND_MS
	});
}

/** The stand-in npm calls of the last hook run. */
function npmCalls() {
	return fs.readFileSync(path.join(work, 'npm.log'), 'utf8').trim().split('\n');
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

/**
 * A remote that moved during the run: rebased and pushed when the new commits
 * touch none of the pushed files, refused when they do.
 * @param {string} base Commit the remote held when the push began.
 * @param {string} head Pushed commit (the current branch).
 * @param {string} input Ref lines of that push.
 */
function movedRemote(base, head, input) {
	const remote = path.join(work, 'remote.git');
	const other = path.join(work, 'other');
	const identity = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];
	const run = (cwd, args) => {
		const result = spawnSync('git', ['-C', cwd, ...args], {
			encoding: 'utf8',
			env: childEnv('pass')
		});
		assert.equal(result.status, 0, `git ${args.join(' ')} failed: ${result.stderr}`);
		return result.stdout.trim();
	};
	run(work, ['init', '-q', '--bare', '-b', 'dev', remote]);
	git(['remote', 'add', 'origin', remote]);
	git(['push', '-q', 'origin', `${base}:refs/heads/dev`]);
	// Unmoved remote: the hook fetches, finds it where it was, and lets git push.
	assert.equal(runHook('pass', input).status, 0);
	// Another clone advances dev while the push is being verified.
	run(work, ['clone', '-q', remote, other]);
	fs.writeFileSync(path.join(other, 'upstream.txt'), 'upstream\n');
	run(other, ['add', 'upstream.txt']);
	run(other, [...identity, 'commit', '-q', '-m', 'upstream']);
	run(other, ['push', '-q', 'origin', 'HEAD:dev']);
	const moved = run(other, ['rev-parse', 'HEAD']);

	const touched = runHook('pass', input, { FAKE_OVERLAP: 'upstream.txt' });
	assert.equal(touched.status, 1, 'a remote that changed the pushed files refuses the push');
	assert.match(touched.stderr, /changed files of this push/);
	assert.equal(run(remote, ['rev-parse', 'dev']), moved, 'a refused push changes nothing');
	assert.equal(git(['rev-parse', 'HEAD']), head, 'a refused push leaves the branch alone');

	const rebased = runHook('pass', input, {
		GIT_COMMITTER_NAME: 'Fixture',
		GIT_COMMITTER_EMAIL: 'fixture@example.invalid'
	});
	assert.equal(rebased.status, 1, 'the stale push itself stops once the rebased one is pushed');
	assert.match(rebased.stderr, /rebased commits were pushed/);
	const pushed = run(remote, ['rev-parse', 'dev']);
	assert.equal(pushed, git(['rev-parse', 'HEAD']), 'the remote holds the rebased branch');
	assert.equal(
		run(remote, ['rev-parse', 'dev~1']),
		moved,
		'the rebased branch sits on the moved remote'
	);
	assert.equal(run(remote, ['log', '-1', '--format=%s', 'dev']), 'head');
}

/**
 * A working branch is measured from the pushed commit the planner names; dev and
 * main are always measured from what they hold.
 * @param {string} head Pushed commit.
 * @param {string} branch Ref lines of a push to a working branch.
 * @param {string} nearby The pushed commit the planner names.
 * @param {string} asked The planner call expected.
 */
function pushedNearby(head, branch, nearby, asked) {
	assert.equal(runHook('pass', branch, { FAKE_BASE: nearby }).status, 0);
	assert.equal(npmCalls()[1], `run --silent verdict -- plan ${nearby} ${head}`);
	assert.match(npmCalls()[2], new RegExp(` --range=${nearby}\\.\\.${head} `));
	assert.equal(runHook('fail', branch, { FAKE_BASE: nearby }).status, 1, 'its gates still count');
	assert.equal(runHook('fail', branch, { FAKE_BASE: head }).status, 0, 'pushed already');
	assert.deepEqual(npmCalls(), [asked]);
	assert.equal(runHook('pass', branch, { FAKE_BASE: 'none' }).status, 1, 'no base, no push');
	for (const trunk of ['dev', 'main']) {
		const input = `refs/heads/topic ${head} refs/heads/${trunk} ${'0'.repeat(40)}\n`;
		assert.equal(runHook('pass', input, { FAKE_BASE: nearby }).status, 0);
		assert.ok(!npmCalls().join('\n').includes(nearby), `${trunk} is measured from what it holds`);
	}
}

async function main() {
	const { base, head } = prepare();
	const input = `refs/heads/dev ${head} refs/heads/dev ${base}\n`;

	const pass = runHook('pass', input);
	assert.equal(pass.status, 0, `a passing verify-change lets the push through: ${pass.stderr}`);
	const calls = npmCalls();
	assert.equal(calls[0], `run --silent verdict -- plan ${base} ${head}`);
	assert.match(
		calls[1],
		new RegExp(`^run --silent verify -- --range=${base}\\.\\.${head} --verdict-out=\\S+$`),
		'the hook verifies exactly the pushed range'
	);
	assert.match(calls[2], new RegExp(`^run --silent verdict -- record ${base} ${head} \\S+$`));
	assert.equal(calls.length, 3, 'a passing run records its verdict');
	assert.match(pass.stderr, /verification took \d+ s/, 'the hook reports its elapsed time');

	const fail = runHook('fail', input);
	assert.equal(fail.status, 1, 'a failing gate refuses the push');
	assert.match(fail.stderr, /refused/);
	assert.ok(!npmCalls().some((call) => call.includes(' record ')), 'a red run records nothing');

	// The same patches already verified: nothing runs.
	const reused = runHook('fail', input, { FAKE_VERDICT: 'reuse' });
	assert.equal(reused.status, 0, `a reused verdict lets the push through: ${reused.stderr}`);
	assert.deepEqual(npmCalls(), [`run --silent verdict -- plan ${base} ${head}`]);
	assert.match(reused.stderr, /reusing the passing verdict/);

	// Upstream touched the patch's files: only the named gates run.
	const partial = runHook('pass', input, { FAKE_VERDICT: 'gates=format' });
	assert.equal(partial.status, 0, partial.stderr);
	assert.match(npmCalls()[1], / --only-gates=format --verdict-out=/);
	assert.equal(runHook('fail', input, { FAKE_VERDICT: 'gates=format' }).status, 1);
	assert.equal(runHook('pass', input, { FAKE_VERDICT: 'bogus' }).status, 1);

	// A rebased branch: the old tip is no ancestor, its own commits count from dev.
	git(['update-ref', 'refs/remotes/origin/dev', base]);
	const identity = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];
	const oldTip = git([
		...[...identity, 'commit-tree', `${base}^{tree}`],
		...['-p', base, '-m', 'before the rebase']
	]);
	const branch = `refs/heads/topic ${head} refs/heads/topic ${oldTip}\n`;
	const asked = `run --silent verdict -- base origin ${head} ${base}`;
	assert.equal(runHook('pass', branch).status, 0);
	assert.equal(npmCalls()[0], asked);
	assert.equal(npmCalls()[1], `run --silent verdict -- plan ${base} ${head}`);
	assert.match(npmCalls()[2], new RegExp(` --range=${base}\\.\\.${head} `));
	assert.equal(runHook('fail', branch).status, 1, 'and they are still verified');
	pushedNearby(head, branch, oldTip, asked);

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

	movedRemote(base, head, input);
	console.log(
		'[OK] pre-push hook: only a verify-change pass lets a push through, an interrupted run aborts it, a verdict is reused and a moved remote gets the rebased commits.'
	);
}

main()
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	})
	.finally(() => fs.rmSync(work, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }));
