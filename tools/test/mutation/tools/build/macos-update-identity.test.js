// tools/test/mutation/tools/build/macos-update-identity.test.js

/**
 * ==============================================================================
 * MODULE: macOS Update Identity Mutation Suite
 * DESCRIPTION:
 * Pins the key, certificate, build-number and signature refusals of
 * macos-update-identity.cjs with freshly generated keys, and its
 * command line with plutil and codesign replaced by a recording fake.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { cli, put, refuses, require, source, temporary } from './lib/macos-release.js';

const identity = require(source('macos/release/macos-update-identity.cjs'));
const { PINNED, differences, staleBuild, verifyArchives } = identity;

const KEY = 'CHbdszVmRmWUKKHzUpmNravMFhzLkUJGkOyeecuBL/s=';
const CERTIFICATE = '759D8AAE58886BAC8886D834F9EEAE52274051BC';

const keyLine = (actual, expected) =>
	`the update key is ${actual}, the published applications carry ${expected}: every installed copy would refuse this release and every later one.`;
const certificateLine = (actual, expected) =>
	`the signing certificate is ${actual}, the published applications carry ${expected}: macOS would ask every user for each permission again.`;
const staleLine = (build, published) =>
	`the build number is ${build}, not above the published ${published}: no installed copy would see this release. It is the run number of ci.yml, which starts again when that file is renamed.`;

test('the pinned identity is the published one', () => {
	assert.equal(PINNED.sparkle_public_key, KEY);
	assert.equal(PINNED.signing_certificate_sha1, CERTIFICATE);
});

test('each differing part of the identity is one line', () => {
	const pinned = { sparkle_public_key: 'K', signing_certificate_sha1: 'C' };
	assert.deepEqual(differences(pinned, pinned), []);
	assert.deepEqual(differences({ ...pinned, sparkle_public_key: 'x' }, pinned), [
		keyLine('x', 'K')
	]);
	assert.deepEqual(differences({ ...pinned, signing_certificate_sha1: 'y' }, pinned), [
		certificateLine('y', 'C')
	]);
	assert.deepEqual(differences({}, pinned), [
		keyLine('absent', 'K'),
		certificateLine('absent (ad hoc signature)', 'C')
	]);
	assert.deepEqual(
		differences({ sparkle_public_key: KEY, signing_certificate_sha1: CERTIFICATE }),
		[]
	);
});

test('only a strictly higher build number is fresh', () => {
	for (const [build, published] of [
		['11', '10'],
		['10.1', '10'],
		['10.0.1', '10'],
		['11', '10.9'],
		['10.10', '10.9'],
		['100', '99.5']
	])
		assert.deepEqual(staleBuild(build, published), [], `${build} > ${published}`);
	for (const [build, published] of [
		['10', '10'],
		['10.0', '10'],
		['10', '10.1'],
		['9.99', '10'],
		['10.9', '10.10'],
		['11a', '10'],
		['a11', '10'],
		['11.', '10'],
		['', '10'],
		['11.a5', '10']
	])
		assert.deepEqual(staleBuild(build, published), [staleLine(build, published)], build);
	assert.deepEqual(staleBuild(undefined, '10'), [staleLine('absent', '10')]);
});

test('the published build defaults to the pinned one', () => {
	assert.deepEqual(staleBuild(PINNED.published_build), [
		staleLine(PINNED.published_build, PINNED.published_build)
	]);
	assert.deepEqual(staleBuild('999999'), []);
});

/** A directory of archives signed with a fresh key, and that public key. */
function signed(t, names) {
	const directory = temporary(t);
	const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
	const encoded = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url').toString(
		'base64'
	);
	const fragment = (payload, length = payload.length) =>
		`sparkle:edSignature="${crypto.sign(null, payload, privateKey).toString('base64')}" length="${length}"\n`;
	for (const name of names) {
		const payload = Buffer.from(name.repeat(30));
		put(path.join(directory, name), payload);
		put(path.join(directory, `_${name}.sig`), fragment(payload));
	}
	return { directory, key: encoded, fragment };
}

test('every signed archive is verified, in name order, others ignored', (t) => {
	const { directory, key } = signed(t, ['b.zip', 'a.tar.xz']);
	put(path.join(directory, 'x_b.zip.sig'), 'junk');
	put(path.join(directory, '_b.zip.sig.bak'), 'junk');
	put(path.join(directory, '_b.zip.sigx'), 'junk');
	put(path.join(directory, '_b.zipXsig'), 'junk');
	put(path.join(directory, '_missing.zip.sig'), 'junk');
	assert.deepEqual(verifyArchives(directory, key), ['a.tar.xz', 'b.zip']);
});

test('a wrong signature, length, key or fragment is refused', (t) => {
	const message =
		'a.zip is not signed with the private key of the published update key: every installed copy would refuse it.';
	const { directory, key, fragment } = signed(t, ['a.zip']);
	const other = signed(t, []);
	refuses(() => verifyArchives(directory, other.key), message);
	refuses(() => verifyArchives(directory), message);
	const payload = fs.readFileSync(path.join(directory, 'a.zip'));
	for (const text of [
		fragment(payload, payload.length + 1),
		fragment(Buffer.from('other'), payload.length),
		'nothing'
	]) {
		put(path.join(directory, '_a.zip.sig'), text);
		refuses(() => verifyArchives(directory, key), message);
	}
});

test('a directory without a signed archive is refused', (t) => {
	const directory = temporary(t);
	put(path.join(directory, 'a.zip'), 'x');
	refuses(() => verifyArchives(directory), `${directory} holds no signed archive.`);
});

/** A preload replacing plutil and codesign, recording every native call. */
function native(t, settings = {}) {
	const log = path.join(temporary(t), 'calls.json');
	const certificate = 'leaf certificate bytes';
	const sha1 = crypto.createHash('sha1').update(certificate).digest('hex').toUpperCase();
	const options = {
		info: { SUPublicEDKey: KEY, CFBundleVersion: '999999' },
		certificate,
		fail: null,
		error: null,
		...settings
	};
	const preload = `
		const fs = require('fs');
		const childProcess = require('child_process');
		require(${JSON.stringify(source('macos/release/macos-update-identity.json'))}).signing_certificate_sha1 = ${JSON.stringify(sha1)};
		const options = ${JSON.stringify(options)};
		const calls = [];
		childProcess.spawnSync = (executable, args, spawn) => {
			calls.push({ executable, args, spawn });
			fs.writeFileSync(${JSON.stringify(log)}, JSON.stringify(calls));
			if (options.error === executable) return { error: new Error('spawn refused') };
			if (options.fail === executable) return { status: 3, stdout: '', stderr: 'bad\\nworse' };
			if (executable === '/usr/bin/plutil')
				return { status: 0, stdout: JSON.stringify(options.info), stderr: '' };
			const prefix = args[1].slice('--extract-certificates='.length);
			if (options.certificate !== null) fs.writeFileSync(prefix + '0', options.certificate);
			return { status: 0, stdout: '', stderr: '' };
		};`;
	return { preload, sha1, calls: () => JSON.parse(fs.readFileSync(log, 'utf8')) };
}

const invoke = (t, args, preload) =>
	cli(t, 'macos/release/macos-update-identity.cjs', args, { preload });
const failure = (text) => `::error title=macOS update identity::${text}\n`;

test('app reads the plist and the leaf certificate, then removes its scratch folder', (t) => {
	const fake = native(t, { info: { SUPublicEDKey: KEY } });
	assert.deepEqual(invoke(t, ['app', '/x/App.app'], fake.preload), {
		status: 0,
		stdout: '/x/App.app carries the published update key and signing certificate.\n',
		stderr: ''
	});
	const [plutil, codesign] = fake.calls();
	assert.equal(plutil.executable, '/usr/bin/plutil');
	assert.deepEqual(plutil.args, ['-convert', 'json', '-o', '-', '/x/App.app/Contents/Info.plist']);
	assert.deepEqual(plutil.spawn, { encoding: 'utf8' });
	assert.equal(codesign.executable, '/usr/bin/codesign');
	assert.equal(codesign.args.length, 3);
	assert.equal(codesign.args[0], '-d');
	assert.equal(codesign.args[2], '/x/App.app');
	const prefix = codesign.args[1].slice('--extract-certificates='.length);
	assert.match(codesign.args[1], /^--extract-certificates=/);
	assert.match(path.basename(path.dirname(prefix)), /^macos-update-identity-/);
	assert.equal(path.basename(prefix), 'certificate');
	assert.equal(fs.existsSync(path.dirname(prefix)), false);
});

test('release also requires a higher build number', (t) => {
	const fresh = native(t);
	assert.equal(invoke(t, ['release', '/a.app'], fresh.preload).status, 0);
	const stale = native(t, { info: { SUPublicEDKey: KEY, CFBundleVersion: '1' } });
	assert.deepEqual(invoke(t, ['release', '/a.app'], stale.preload), {
		status: 1,
		stdout: '',
		stderr: failure(`/a.app: ${staleLine('1', PINNED.published_build)}`)
	});
	assert.equal(invoke(t, ['app', '/a.app'], stale.preload).status, 0);
});

test('every difference is reported on one annotation, lines joined by %0A', (t) => {
	const fake = native(t, { info: {}, certificate: null });
	assert.deepEqual(invoke(t, ['app', '/a.app'], fake.preload), {
		status: 1,
		stdout: '',
		stderr: failure(
			`/a.app: ${keyLine('absent', KEY)}%0A${certificateLine('absent (ad hoc signature)', fake.sha1)}`
		)
	});
});

test('a native tool that fails or cannot start stops the check', (t) => {
	const failed = native(t, { fail: '/usr/bin/plutil' });
	assert.equal(
		invoke(t, ['app', '/a.app'], failed.preload).stderr,
		failure('/usr/bin/plutil failed: 3%0Abad%0Aworse')
	);
	const unstarted = native(t, { error: '/usr/bin/codesign' });
	const result = invoke(t, ['app', '/a.app'], unstarted.preload);
	assert.equal(result.stderr, failure('spawn refused'));
	assert.equal(result.status, 1);
});

test('archives verifies each directory with the pinned key', (t) => {
	const first = signed(t, ['a.zip', 'b.zip']);
	const second = signed(t, ['c.zip']);
	const preload = `
		const pinned = require(${JSON.stringify(source('macos/release/macos-update-identity.json'))});
		pinned.sparkle_public_key = ${JSON.stringify(first.key)};`;
	assert.deepEqual(invoke(t, ['archives', first.directory], preload), {
		status: 0,
		stdout: `${first.directory}: a.zip, b.zip verify with the published update key.\n`,
		stderr: ''
	});
	const both = invoke(t, ['archives', first.directory, second.directory], preload);
	assert.equal(both.status, 1);
	assert.match(both.stderr, /c\.zip is not signed/);
});

test('any other invocation fails with the usage', (t) => {
	const fake = native(t);
	const usage = failure(
		'Usage: macos-update-identity.cjs app|release <application> | archives <directory>...'
	);
	for (const args of [[], ['app'], ['app', 'a', 'b'], ['release'], ['archives'], ['other', 'a']])
		assert.deepEqual(invoke(t, args, fake.preload), { status: 1, stdout: '', stderr: usage });
});
