// tools/test/test-windows-stable-signing-retirement.cjs

/**
 * ==============================================================================
 * MODULE: Stable Windows Signing Exception Test
 * DESCRIPTION:
 * While the exception stands it admits only an unsigned stable exe of this
 * source and digest, and each push to a release channel reads it again.
 * Once SignPath signs the stable exe, retiring the unsigned exception is one
 * step: delete {github}/ci/stable_windows_signing_exception.json. This test
 * proves that step leaves a working, strict gate: an absent file is the
 * retired state, every unsigned stable receipt is then refused, a signed
 * stable release is still admitted, the dev channel is unchanged, and no test
 * that reads the exception needs the file to exist.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { matching } = require('../lib/path_pattern.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT: root, rel, abs: repoAbs, expand: repoPath } = require('#paths');
const Signing = require('../ci/release/windows-stable-signing.cjs');
const { app } = require('../lib/product/identifiers.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const head = execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim();
let passed = 0;
const check = (label, action) => {
	try {
		action();
	} catch (error) {
		error.message = `${label}: ${error.message}`;
		throw error;
	}
	passed++;
};

const stableEnv = (overrides = {}) => ({
	GITHUB_ACTIONS: 'true',
	GITHUB_REPOSITORY: 'adrienm7/ergopti',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/main',
	GITHUB_SHA: head,
	ERGOPTI_DEV_RELEASE_RELEASE: 'true',
	ERGOPTI_DEV_RELEASE_PRERELEASE: 'false',
	ERGOPTI_DEV_RELEASE_CHANNEL: 'main',
	ERGOPTI_DEV_RELEASE_TAG: 'v1.0.1',
	ERGOPTI_DEV_RELEASE_VERSION: '1.0.1',
	...overrides
});

// Runs the CLI entry with a given exception state and returns what it printed.
function run(args, env, policy) {
	const lines = [];
	const log = console.log;
	console.log = (line) => lines.push(line);
	try {
		Signing.main(args, env, policy);
	} finally {
		console.log = log;
	}
	return lines;
}

check('the shipped exception is still admitted, or already retired', () => {
	const file = repoAbs('github', 'ci', 'stable_windows_signing_exception.json');
	if (fs.existsSync(file)) {
		assert.deepEqual(Signing.POLICY, JSON.parse(fs.readFileSync(file, 'utf8')));
		assert.deepEqual({ ...Signing.POLICY, authorized: true }, Signing.EXCEPTION_RECORD);
	} else assert.equal(Signing.POLICY, null);
});

check('an absent exception file is the retired state; any other read failure refuses', () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-signing-exception-'));
	try {
		assert.equal(Signing.loadPolicy(path.join(dir, 'absent.json')), null);
		assert.throws(() => Signing.loadPolicy(dir), /EISDIR|EPERM|EACCES/);
		const altered = path.join(dir, 'altered.json');
		fs.writeFileSync(altered, JSON.stringify({ ...Signing.EXCEPTION_RECORD, channel: 'dev' }));
		assert.throws(() => Signing.loadPolicy(altered), /not admitted/);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

check('a retired exception refuses every unsigned stable receipt', () => {
	const env = stableEnv({
		ERGOPTI_WINDOWS_AUTHENTICODE_STATUS: 'NotSigned',
		ERGOPTI_UNSIGNED_ARTIFACT_SHA256: 'b'.repeat(64)
	});
	assert.throws(() => run(['--receipt'], env, null), /retired: a stable release must be signed/);
	const unnamed = { ...env, ERGOPTI_UNSIGNED_ARTIFACT_SHA256: undefined };
	assert.throws(
		() => run(['--receipt'], unnamed, Signing.EXCEPTION_RECORD),
		/not admitted/,
		'a receipt names the exact file it admits'
	);
	const receipt = JSON.parse(run(['--receipt'], env, Signing.EXCEPTION_RECORD)[0]);
	assert.equal(
		receipt.signature,
		'NotSigned',
		'the same build is admitted while the exception lives'
	);
});

check('a retired exception still publishes a signed stable release, and only that', () => {
	// Without release-assets/windows-signing-qualification.json, as a signed build leaves it.
	assert.equal(
		fs.existsSync(path.join(root, 'release-assets', 'windows-signing-qualification.json')),
		false
	);
	assert.deepEqual(
		run(['--publication-admit'], stableEnv({ ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'true' }), null),
		['ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE=']
	);
	assert.throws(
		() =>
			run(
				['--publication-admit'],
				stableEnv({ ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'false' }),
				null
			),
		/not admitted/
	);
	const dev = stableEnv({
		GITHUB_REF: 'refs/heads/dev',
		ERGOPTI_DEV_RELEASE_PRERELEASE: 'true',
		ERGOPTI_DEV_RELEASE_CHANNEL: 'dev',
		ERGOPTI_DEV_RELEASE_TAG: 'v1.0.1-dev.1',
		ERGOPTI_DEV_RELEASE_VERSION: '1.0.1-dev.1',
		ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'false'
	});
	assert.deepEqual(run(['--publication-admit'], dev, null), [
		'ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE='
	]);
});

check('a retired exception refuses a receipt that the admitted record built', () => {
	const context = {
		github_actions: 'true',
		repository: 'adrienm7/ergopti',
		event_name: 'push',
		ref: 'refs/heads/main',
		release: true,
		prerelease: 'false',
		channel: 'main',
		tag: 'v1.0.1',
		version: '1.0.1'
	};
	const sha = 'a'.repeat(40);
	const hash = 'b'.repeat(64);
	const clock = new Date('2026-11-18T09:00:00Z');
	const value = Signing.receipt(context, sha, sha, hash, clock, Signing.EXCEPTION_RECORD);
	Signing.validateReceipt(value, context, sha, sha, hash, clock, Signing.EXCEPTION_RECORD);
	assert.throws(
		() => Signing.validateReceipt(value, context, sha, sha, hash, clock, null),
		/retired/
	);
});

// One stable release under the standing exception.
const context = {
	github_actions: 'true',
	repository: 'adrienm7/ergopti',
	event_name: 'push',
	ref: 'refs/heads/main',
	release: true,
	prerelease: 'false',
	channel: 'main',
	tag: 'v1.0.1',
	version: '1.0.1'
};
const source = 'a'.repeat(40),
	// The one shipped exe is bound by its own digest.
	hash = 'b'.repeat(64),
	clock = new Date('2026-10-11T09:00:00Z');
// The shipped exception may be deleted: the fixture is its one admissible record.
const proposed = { ...Signing.EXCEPTION_RECORD };

check('the standing exception admits one stable release from its own source', () => {
	if (Signing.POLICY === null || !Signing.POLICY.authorized)
		assert.throws(() => Signing.admit(context, source, source, clock));
	else Signing.admit(context, source, source, clock);
	Signing.admit(context, source, source, clock, proposed);
	Signing.admit(context, source, source, clock, proposed);
	Signing.admit(context, source, source, new Date('2027-10-11T07:00:00Z'), proposed);
	Signing.admit({ ...context, tag: 'v1.0.2', version: '1.0.2' }, source, source, clock, proposed);
	Signing.requireFreshUnsigned('true');
	for (const value of ['false', undefined, '', true]) {
		assert.throws(() => Signing.requireFreshUnsigned(value));
	}
	for (const patch of [
		{ github_actions: 'false' },
		{ event_name: 'workflow_dispatch' },
		{ event_name: 'pull_request' },
		{ ref: 'refs/heads/dev' },
		{ release: false },
		{ prerelease: 'true' },
		{ channel: 'dev' },
		{ tag: 'v1.0.0' },
		{ version: '1.0.0' },
		{ repository: 'foreign/repository' }
	]) {
		assert.throws(() => Signing.admit({ ...context, ...patch }, source, source, clock, proposed));
	}
	assert.throws(() => Signing.admit(context, source, 'c'.repeat(40), clock, proposed));
	assert.throws(() => Signing.admit(context, 'A'.repeat(40), 'A'.repeat(40), clock, proposed));
	Signing.admit(context, source, source, new Date('2026-10-11T07:00:00Z'), proposed);
	assert.throws(() => Signing.admit(context, source, source, new Date('invalid'), proposed));
	assert.throws(() =>
		Signing.admit(context, source, source, clock, {
			...Signing.EXCEPTION_RECORD,
			authorized: false
		})
	);
});

check('its receipt is bound to the exe, the source and the digest, and its notice says so', () => {
	const value = Signing.receipt(context, source, source, hash, clock, proposed);
	Signing.validateReceipt(value, context, source, source, hash, clock, proposed);
	assert.equal(value.artifact, app.exe);
	assert.equal(value.sha256, hash);
	for (const digest of ['B'.repeat(64), 'b'.repeat(63), '', undefined])
		assert.throws(() => Signing.receipt(context, source, source, digest, clock, proposed));
	for (const patch of [
		{ signature: 'Valid' },
		{ qualified: true },
		{ tests: 'deferred' },
		{ source_sha: 'c'.repeat(40) },
		{ sha256: 'd'.repeat(64) },
		{ tag: 'v1.0.2' },
		{ artifact: 'foreign.exe' },
		{ extra: true }
	]) {
		assert.throws(() =>
			Signing.validateReceipt(
				{ ...value, ...patch },
				context,
				source,
				source,
				hash,
				clock,
				proposed
			)
		);
	}
	assert(Signing.notice(source, context.tag).includes('UNSIGNED / qualified:false'));
	assert(Signing.notice(source, context.tag).includes('SignPath Foundation'));
	assert.equal(value.tests, 'mandatory');
	assert(Signing.notice(source, context.tag).includes('v1.0.1/windows-signing-qualification.json'));
	assert(Signing.notice(source, context.tag).includes('All tests, build, package'));
	for (const version of [
		'1.0.2-dev.1',
		'01.0.2',
		'1.0',
		'',
		undefined,
		{ toString: () => '1.0.2' }
	]) {
		assert.throws(() =>
			Signing.admit({ ...context, tag: 'v' + version, version }, source, source, clock, proposed)
		);
	}
	assert(Signing.notice(source, 'v1.0.2').includes('v1.0.2/windows-signing-qualification.json'));
	assert.throws(() => Signing.notice(source, 'v1.0.2-dev.1'));
	assert.throws(() => Signing.validatePolicy({ ...proposed, expires_at: '2027-01-01T00:00:00Z' }));
	assert.throws(() =>
		Signing.admit(context, source, source, new Date('2026-10-10T23:59:59.999Z'), proposed)
	);
});

check('the signing evidence is read again just before each push to a release channel', () => {
	// The pushes live in the shared publication action ci-release.yml runs.
	const workflow = readSpelled(
		path.join(root, rel('github', 'actions', 'publish-release', 'action.yml'))
	);
	const guard = `node ${rel('tools.ci', 'release/windows-stable-signing.cjs')} --publication-admit >/dev/null`;
	const requireGuard = (source, push) => {
		assert.equal(source.split(push).length, 2, 'the publication push must be unique');
		const before = source.slice(0, source.indexOf(push)).trimEnd();
		assert.equal(
			before.slice(before.lastIndexOf('\n') + 1).trim(),
			guard,
			'fresh admission must precede publication'
		);
	};
	for (const push of [
		'git -C "$worktree" push origin "HEAD:refs/heads/${branch}"',
		'git -C "$tap" push origin HEAD'
	]) {
		requireGuard(workflow, push);
		const guarded = guard + '\n            ' + push;
		assert.ok(workflow.includes(guarded), 'the control must withdraw the executed guard');
		assert.throws(
			() => requireGuard(workflow.replace(guarded, push), push),
			/fresh admission must precede/
		);
	}
});

check('no test needs the exception file to exist', () => {
	// Deleting the file must not break a test that copies or reads it.
	const tests = repoAbs('tools.test');
	for (const name of fs.readdirSync(tests).filter((entry) => entry.endsWith('.cjs'))) {
		const text = fs.readFileSync(path.join(tests, name), 'utf8');
		// POLICY is null once retired: a property read must follow a null check.
		for (const match of text.matchAll(/\bsigning\.POLICY\./gi))
			assert.match(
				text.slice(Math.max(0, match.index - 40), match.index),
				/POLICY === null \|\| !$/,
				name + ' reads a property of POLICY without a null check'
			);
		for (const match of text.matchAll(
			matching.g`'{github}/ci/stable_windows_signing_exception\.json'`
		)) {
			const before = text.slice(Math.max(0, match.index - 200), match.index);
			const after = text.slice(match.index, match.index + 200);
			assert.ok(
				/\.\.\.\[[^\]]*$/.test(before) &&
					/^[^\]]*\]\.filter\(\(file\) =>\s*fs\.existsSync/.test(after),
				name + ' copies the exception file without an existence filter'
			);
		}
	}
});

console.log(`[OK] stable Windows signing exception retirement: ${passed} check(s)`);
