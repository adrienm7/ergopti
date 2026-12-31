// tools/test/test-macos-update-identity.cjs

/**
 * ==============================================================================
 * MODULE: macOS Update Identity Check
 * DESCRIPTION:
 * A release built with another update key, or signed by another certificate,
 * installs well by hand and then loses every installed copy or every user's
 * permissions. This checks that the release gate tells each case apart and that
 * the application build runs it before anything is published.
 *
 * FEATURES & RATIONALE:
 * 1. Real signatures: a throwaway EdDSA key signs real files, and the gate
 *    accepts them only with the public key that belongs to it.
 * 2. The gate must sit between the build and the signature, and the archives
 *    must be verified after it: either one elsewhere would let a release out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	PINNED,
	differences,
	staleBuild,
	verifyArchives
} = require('../build/macos/release/macos-update-identity.cjs');

const ACTION = repoPaths.abs('github', 'actions/build-macos/action.yml');

/** A throwaway Sparkle key pair: the public half in the form Info.plist carries. */
function keyPair() {
	const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
	const raw = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url');
	return { privateKey, sparkle: raw.toString('base64') };
}

function writeSigned(directory, name, payload, privateKey) {
	const signature = crypto.sign(null, payload, privateKey).toString('base64');
	fs.writeFileSync(path.join(directory, name), payload);
	fs.writeFileSync(
		path.join(directory, `_${name}.sig`),
		`sparkle:edSignature="${signature}" length="${payload.length}"\n`
	);
}

function checkPinned() {
	assert.equal(Buffer.from(PINNED.sparkle_public_key, 'base64').length, 32, 'an EdDSA public key');
	assert.match(PINNED.signing_certificate_sha1, /^[0-9A-F]{40}$/);
}

function checkDifferences() {
	assert.deepEqual(differences({ ...PINNED }), []);
	const key = differences({ ...PINNED, sparkle_public_key: keyPair().sparkle });
	assert.equal(key.length, 1);
	assert.match(key[0], /update key/);
	const certificate = differences({ ...PINNED, signing_certificate_sha1: '0'.repeat(40) });
	assert.equal(certificate.length, 1);
	assert.match(certificate[0], /signing certificate/);
	const adHoc = differences({ sparkle_public_key: PINNED.sparkle_public_key });
	assert.match(adHoc.join(), /ad hoc signature/, 'a release without a certificate is refused');
	assert.equal(differences({}).length, 2, 'an application without a key or certificate is refused');
}

/** Sparkle orders the numbers between the dots, a missing one as 0. */
function checkBuildNumber() {
	for (const higher of ['5048', '5241', '5047.11', '5048.1'])
		assert.deepEqual(staleBuild(higher, '5047.10'), [], higher);
	for (const stale of ['1', '5047', '5047.9', '5047.10', '5047.10.0', '999', '', undefined, 'dev'])
		assert.match(staleBuild(stale, '5047.10').join(), /ci\.yml/, `${stale} is refused`);
	assert.deepEqual(staleBuild('9'.repeat(4) + '9'), [], 'the published number is read');
}

function checkArchives() {
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'macos-update-identity-test-'));
	try {
		const mine = keyPair();
		assert.throws(() => verifyArchives(directory, mine.sparkle), /no signed archive/);
		writeSigned(directory, 'App.zip', Buffer.from('first archive'), mine.privateKey);
		// A signature whose archive went to another folder is that folder's to verify.
		fs.writeFileSync(path.join(directory, '_Elsewhere.zip.sig'), 'not read here');
		assert.deepEqual(verifyArchives(directory, mine.sparkle), ['App.zip']);
		assert.throws(() => verifyArchives(directory, keyPair().sparkle), /published update key/);
		writeSigned(directory, 'Other.zip', Buffer.from('second archive'), keyPair().privateKey);
		assert.throws(() => verifyArchives(directory, mine.sparkle), /Other\.zip/);
		fs.rmSync(path.join(directory, 'Other.zip'));
		fs.writeFileSync(path.join(directory, 'App.zip'), 'other archive');
		assert.throws(() => verifyArchives(directory, mine.sparkle), /App\.zip/);
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

function checkBuildOrder() {
	const action = fs.readFileSync(ACTION, 'utf8');
	const order = [
		'/build_macos_app.sh 2>&1',
		'/macos-update-identity.cjs release build/macos/',
		'/macos-release-aliases.cjs sign ',
		'/macos-update-identity.cjs archives build/macos build/macos/aliases',
		'- name: Generate Sparkle appcast'
	].map((text) => {
		assert.equal(action.split(text).length, 2, `the application build runs once: ${text}`);
		return action.indexOf(text);
	});
	assert.deepEqual(
		order,
		[...order].sort((a, b) => a - b),
		'the identity is checked before the signature, the archives before the feed'
	);
}

checkPinned();
checkDifferences();
checkBuildNumber();
checkArchives();
checkBuildOrder();
console.log(
	'test-macos-update-identity: a release keeps the published update key and certificate.'
);
