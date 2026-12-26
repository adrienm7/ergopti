// tools/test/test-ci-stable-signing-publication.cjs

/**
 * ==============================================================================
 * MODULE: Stable Windows Signing Publication Tests
 * DESCRIPTION:
 * Runs the publication guard of the unsigned stable Windows exception on
 * planted release assets: which release it admits, the note it publishes and
 * everything it refuses.
 *
 * ROOT CAUSE ENCODED:
 * The guard's path with a receipt, the one that publishes an unsigned exe, had
 * only a slow release test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Signing = require('../ci/release/windows-stable-signing.cjs');
const { app, hosts } = require('../lib/product/identifiers.cjs');
const { shared } = require('../lib/paths.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const { github } = JSON.parse(fs.readFileSync(shared('updater', 'data', 'defaults.json'), 'utf8'));
const RELEASES = `https://${hosts.github}/${github.owner}/${github.repo}/releases`;
const SCRIPT = require.resolve('../ci/release/windows-stable-signing.cjs');
const HEAD = execFileSync('git', ['rev-parse', 'HEAD'], {
	cwd: REPO_ROOT,
	encoding: 'utf8'
}).trim();
const RECORD = Signing.EXCEPTION_RECORD;
const RECEIPT = 'windows-signing-qualification.json';
const IMAGE = 'the exe';
const HASH = crypto.createHash('sha256').update(IMAGE).digest('hex');
const REFUSED = /^Error: Unsigned stable Windows signature exception is not admitted\.$/;
const context = (more = {}) => ({
	github_actions: 'true',
	repository: RECORD.repository,
	event_name: 'push',
	ref: 'refs/heads/main',
	release: true,
	prerelease: 'false',
	channel: 'main',
	tag: 'v1.0.1',
	version: '1.0.1',
	...more
});
const environment = (more = {}) => ({
	GITHUB_ACTIONS: 'true',
	GITHUB_REPOSITORY: RECORD.repository,
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/main',
	GITHUB_SHA: HEAD,
	ERGOPTI_DEV_RELEASE_RELEASE: 'true',
	ERGOPTI_DEV_RELEASE_PRERELEASE: 'false',
	ERGOPTI_DEV_RELEASE_CHANNEL: 'main',
	ERGOPTI_DEV_RELEASE_TAG: 'v1.0.1',
	ERGOPTI_DEV_RELEASE_VERSION: '1.0.1',
	ERGOPTI_WINDOWS_CREATE_RELEASE: 'true',
	...more
});

const assets = fs.mkdtempSync(path.join(os.tmpdir(), 'release-assets-'));
const real = { existsSync: fs.existsSync, readFileSync: fs.readFileSync };
const planted = (file) => {
	const inside = path.relative(path.join(REPO_ROOT, 'release-assets'), String(file));
	return inside.startsWith('..') || path.isAbsolute(inside) ? file : path.join(assets, inside);
};

/** Runs the command with the release assets read from the planted folder. */
function command(args, env = environment(), policy = RECORD) {
	const lines = [];
	const log = console.log;
	console.log = (line) => lines.push(line);
	fs.existsSync = (file) => real.existsSync(planted(file));
	fs.readFileSync = (file, options) => real.readFileSync(planted(file), options);
	try {
		Signing.main(args, env, policy);
	} finally {
		console.log = log;
		Object.assign(fs, real);
	}
	return lines;
}

/** Plants the built exe and, unless null, its receipt. */
function plant(receipt) {
	fs.rmSync(assets, { recursive: true, force: true });
	fs.mkdirSync(assets);
	fs.writeFileSync(path.join(assets, app.exe), IMAGE);
	if (receipt !== null) fs.writeFileSync(path.join(assets, RECEIPT), JSON.stringify(receipt));
}

const NOTE = 'ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE=';
const publish = (env, policy) => command(['--publication-admit'], env, policy);

function theReceiptSaysTheExeIsUnsigned() {
	const env = environment({
		ERGOPTI_WINDOWS_AUTHENTICODE_STATUS: 'NotSigned',
		ERGOPTI_UNSIGNED_ARTIFACT_SHA256: HASH
	});
	const [line] = command(['--receipt'], env);
	const value = JSON.parse(line);
	assert.deepEqual(value, {
		schema: 1,
		scope: RECORD.id,
		source_sha: HEAD,
		tag: 'v1.0.1',
		version: '1.0.1',
		artifact: app.exe,
		sha256: HASH,
		signature: 'NotSigned',
		qualified: false,
		tests: 'mandatory'
	});
	for (const status of [undefined, 'Valid'])
		assert.throws(
			() => command(['--receipt'], { ...env, ERGOPTI_WINDOWS_AUTHENTICODE_STATUS: status }),
			REFUSED,
			String(status)
		);
	assert.throws(
		() => command(['--receipt'], { ...env, ERGOPTI_UNSIGNED_ARTIFACT_SHA256: 'no hash' }),
		REFUSED
	);
	return value;
}

function theStablePublicationCarriesTheNote(value) {
	plant(value);
	const note =
		`WINDOWS AUTHENTICODE UNSIGNED / qualified:false (source ${HEAD}): ${app.exe} ` +
		'has no Windows code-signing certificate for this v1.0.1 release. ' +
		'All tests, build, package, source and asset integrity, and installation checks ' +
		'remain mandatory. Windows may show an unknown-publisher warning. ' +
		`[Signature evidence](${RELEASES}/download/v1.0.1/${RECEIPT}). ` +
		'Future signing requires SignPath Foundation enrollment and qualified GitHub integration.';
	assert.deepEqual(publish(), [NOTE + note]);
	// A release already created, or a configured signer, admits no unsigned asset.
	for (const more of [
		{ ERGOPTI_WINDOWS_CREATE_RELEASE: 'false' },
		{ ERGOPTI_WINDOWS_CREATE_RELEASE: undefined },
		{ ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'true' }
	])
		assert.throws(() => publish(environment(more)), REFUSED, JSON.stringify(more));
	for (const changed of [
		{ ...value, sha256: 'c'.repeat(64) },
		{ ...value, tag: 'v1.0.2' },
		{ ...value, extra: 1 }
	]) {
		plant(changed);
		assert.throws(() => publish(), REFUSED, JSON.stringify(changed));
	}
	plant(null);
	assert.throws(() => publish(), REFUSED, 'an unsigned build leaves its receipt');
	assert.deepEqual(publish(environment({ ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'true' })), [NOTE]);
}

function theOtherChannelsCarryNone(value) {
	const dev = environment({
		ERGOPTI_DEV_RELEASE_CHANNEL: 'dev',
		ERGOPTI_WINDOWS_SIGNING_CONFIGURED: 'false'
	});
	plant(null);
	assert.deepEqual(publish(dev), [NOTE]);
	plant(value);
	assert.throws(() => publish(dev), REFUSED, 'a stable receipt has no place beside a dev asset');
	for (const args of [[], ['--other'], ['--receipt', 'x'], ['--publication-admit', 'x']])
		assert.throws(() => command(args), REFUSED, args.join(' '));
}

function theExceptionAdmitsOnlyItsRelease() {
	const at = new Date(`${RECORD.authorization_date}T00:00:00Z`);
	const admit = (given, policy = RECORD, now = at) => Signing.admit(given, HEAD, HEAD, now, policy);
	assert.equal(admit(context()), undefined, 'admitted from the day it was authorized');
	assert.throws(() => admit(context(), RECORD, new Date(at.getTime() - 1)), REFUSED);
	const off = { ...RECORD, authorized: false };
	assert.equal(Signing.validatePolicy(off), off, 'the file may be kept and switched off');
	assert.throws(() => admit(context(), off), REFUSED);
	for (const altered of [
		{ ...RECORD, qualified: true },
		{ ...RECORD, extra: 1 }
	])
		assert.throws(() => admit(context(), altered), REFUSED, JSON.stringify(altered));
	for (const [source, tag] of [
		['dev', 'v1.0.1'],
		[HEAD, 'v1.0.1-dev.1'],
		[HEAD, 1]
	])
		assert.throws(() => Signing.notice(source, tag), REFUSED, `${source} ${tag}`);
	for (const given of [null, 'context', { ...context(), extra: 1 }])
		assert.throws(() => admit(given), REFUSED, JSON.stringify(given));
	for (const given of [null, [], 'policy'])
		assert.throws(() => Signing.validatePolicy(given), REFUSED, JSON.stringify(given));
}

function theCommandFailsWithItsReason() {
	const done = spawnSync(process.execPath, [SCRIPT, '--nothing'], { encoding: 'utf8' });
	assert.equal(done.status, 1);
	assert.equal(done.stderr, 'Unsigned stable Windows signature exception is not admitted.\n');
	assert.equal(done.stdout, '');
	// A dev publication from a checkout without release assets is admitted.
	const admitted = spawnSync(process.execPath, [SCRIPT, '--publication-admit'], {
		encoding: 'utf8',
		env: { ...process.env, ...environment({ ERGOPTI_DEV_RELEASE_CHANNEL: 'dev' }) }
	});
	assert.equal(admitted.status, 0, admitted.stderr);
	assert.equal(admitted.stdout, `${NOTE}\n`);
	assertSilentImport(SCRIPT);
}

try {
	const value = theReceiptSaysTheExeIsUnsigned();
	theStablePublicationCarriesTheNote(value);
	theOtherChannelsCarryNone(value);
	theExceptionAdmitsOnlyItsRelease();
	theCommandFailsWithItsReason();
	console.log('PASS stable Windows signing: the unsigned exe is published only with its receipt');
} finally {
	fs.rmSync(assets, { recursive: true, force: true });
}
