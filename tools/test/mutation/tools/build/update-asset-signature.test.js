// tools/test/mutation/tools/build/update-asset-signature.test.js

/**
 * ==============================================================================
 * MODULE: Update Asset Signature Unit Tests
 * DESCRIPTION:
 * update-asset-signature.cjs with throwaway keys and temporary files: policy
 * admission, the signed record, signing and verification, the release lane
 * decision and every command of the CLI.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const require = createRequire(import.meta.url);
const { BUILD, load, tmp } = harness;
const signing = require(path.join(BUILD, 'release/update-asset-signature.cjs'));

const PAIR = signing.generateKeyPair();
const OTHER = signing.generateKeyPair();
const USAGE =
	'Usage: sign <asset>... | release-sign <asset>... | expects-signatures | ' +
	'verify <public-key-spki-base64> <asset>... | keygen';
const UNPROVISIONED =
	'::warning::asset_signing.json names no verification key yet: the updaters cannot check these signatures.';

/** A policy over the throwaway key. */
const policy = (extra = {}) => ({
	schema_version: 1,
	algorithm: 'ecdsa-p256-sha256',
	signature_suffix: '.sig',
	record_header: 'head',
	public_key_spki_base64: PAIR.publicKeySpkiBase64,
	enforcement: 'off',
	...extra
});

const spki = (type, options) =>
	crypto.generateKeyPairSync(type, options).publicKey.export({ type: 'spki', format: 'der' });
const pem = (type, options) =>
	crypto.generateKeyPairSync(type, options).privateKey.export({ type: 'pkcs8', format: 'pem' });

const record = (name, content) =>
	`head\n${name}\n${content.length}\n${crypto.createHash('sha256').update(content).digest('hex')}\n`;

test('a generated pair is a P-256 PEM and a base64 SPKI key', () => {
	assert.match(PAIR.privateKeyPem, /^-----BEGIN PRIVATE KEY-----\n/);
	const key = crypto.createPublicKey({
		key: Buffer.from(PAIR.publicKeySpkiBase64, 'base64'),
		format: 'der',
		type: 'spki'
	});
	assert.equal(key.asymmetricKeyDetails.namedCurve, 'prime256v1');
});

test('the policy admits only the implemented version', () => {
	const version = 'The update signing policy is not the version this tool implements.';
	assert.throws(() => signing.validatePolicy(policy({ schema_version: 2 })), { message: version });
	assert.throws(() => signing.validatePolicy(policy({ algorithm: 'ed25519' })), {
		message: version
	});
	assert.throws(() => signing.validatePolicy(policy({ enforcement: 'on' })), {
		message: 'The update signing enforcement is neither "off" nor "required".'
	});
	assert.throws(() => signing.validatePolicy(policy({ public_key_spki_base64: null })), {
		message: 'The update signing public key is not a string.'
	});
});

test('the verification key must be P-256, and required needs one', () => {
	for (const enforcement of ['off', 'required']) {
		const good = policy({ enforcement });
		assert.equal(signing.validatePolicy(good), good);
	}
	const unprovisioned = policy({ public_key_spki_base64: '' });
	assert.equal(signing.validatePolicy(unprovisioned), unprovisioned);
	for (const key of [spki('ed25519'), spki('ec', { namedCurve: 'secp384r1' })])
		assert.throws(
			() => signing.validatePolicy(policy({ public_key_spki_base64: key.toString('base64') })),
			{ message: 'The update signing public key is not an ECDSA P-256 key.' }
		);
	assert.throws(
		() => signing.validatePolicy(policy({ public_key_spki_base64: '', enforcement: 'required' })),
		{
			message:
				'The update signing policy requires signatures but names no public key: ' +
				`provision the key first (${repoPaths.rel('docs.tooling', 'update-signing.md')}).`
		}
	);
});

test('the shared policy is loaded and admitted', () => {
	const file = repoPaths.abs('updater', 'data', 'asset_signing.json');
	assert.deepEqual(signing.loadPolicy(), JSON.parse(fs.readFileSync(file, 'utf8')));
});

test('signatures are expected once required or a key is named', () => {
	const empty = { public_key_spki_base64: '' };
	assert.equal(signing.signaturesExpected(policy({ ...empty })), false);
	assert.equal(signing.signaturesExpected(policy({ ...empty, enforcement: 'required' })), true);
	assert.equal(signing.signaturesExpected(policy()), true);
});

test('the record binds header, name, size and digest', () => {
	const digest = 'a'.repeat(64);
	assert.equal(signing.canonicalRecord('h', 'n.x_-', 0, digest), `h\nn.x_-\n0\n${digest}\n`);
	assert.ok(signing.canonicalRecord('h', 'n'.repeat(128), 1, digest));
	for (const name of ['', 'n'.repeat(129), 'a/b', '/a', 'a ', 'a\n'])
		assert.throws(() => signing.canonicalRecord('h', name, 1, digest), {
			message: 'The asset name is not a plain file name.'
		});
	for (const size of [-1, 1.5, '1', NaN])
		assert.throws(() => signing.canonicalRecord('h', 'n', size, digest), {
			message: 'The asset size is not a count of bytes.'
		});
	for (const bad of ['a'.repeat(63), 'a'.repeat(65), `x${digest}`, `${digest}x`, 'A'.repeat(64)])
		assert.throws(() => signing.canonicalRecord('h', 'n', 1, bad), {
			message: 'The asset digest is not lowercase SHA-256 hex.'
		});
});

test('the record of a file uses its base name and bytes', (t) => {
	const dir = tmp(t, { 'a.bin': 'content' });
	assert.equal(signing.recordOfFile(policy(), path.join(dir, 'a.bin')), record('a.bin', 'content'));
});

test('a signature is the raw r||s of the record and verifies only it', () => {
	const signature = signing.signRecord(PAIR.privateKeyPem, 'récord');
	assert.equal(Buffer.from(signature, 'base64').length, 64);
	const key = crypto.createPublicKey(PAIR.privateKeyPem);
	assert.ok(
		crypto.verify(
			'sha256',
			Buffer.from('récord', 'utf8'),
			{ key, dsaEncoding: 'ieee-p1363' },
			Buffer.from(signature, 'base64')
		)
	);
	assert.equal(signing.verifyRecord(PAIR.publicKeySpkiBase64, 'récord', signature), true);
	assert.equal(signing.verifyRecord(PAIR.publicKeySpkiBase64, 'record', signature), false);
	assert.equal(signing.verifyRecord(OTHER.publicKeySpkiBase64, 'récord', signature), false);
});

test('a signature that is not 64 bytes of canonical base64 is refused unread', () => {
	const signature = signing.signRecord(PAIR.privateKeyPem, 'r');
	assert.equal(signing.verifyRecord(PAIR.publicKeySpkiBase64, 'r', `${signature}\n`), false);
	assert.equal(signing.verifyRecord(PAIR.publicKeySpkiBase64, 'r', ` ${signature}`), false);
	// A short signature never reaches the key.
	assert.equal(signing.verifyRecord('not a key', 'r', Buffer.alloc(63).toString('base64')), false);
	assert.equal(signing.verifyRecord('not a key', 'r', `${signature} `), false);
	assert.throws(() => signing.verifyRecord('not a key', 'r', signature));
});

test('only a P-256 key signs', () => {
	for (const key of [pem('ed25519'), pem('ec', { namedCurve: 'secp384r1' })])
		assert.throws(() => signing.signRecord(key, 'r'), {
			message: 'The signing key is not an ECDSA P-256 key.'
		});
});

/** Runs releaseSign over two temporary assets. */
function release(t, pol, env, names = ['a.bin', 'b.bin']) {
	const dir = tmp(t, { 'a.bin': 'A', 'b.bin': 'BB' });
	const files = names.map((name) => path.join(dir, name));
	const lines = [];
	let error;
	try {
		signing.releaseSign(pol, env, files, (line) => lines.push(line));
	} catch (thrown) {
		error = thrown;
	}
	return { dir, lines, error, made: fs.readdirSync(dir).filter((n) => n.endsWith('.sig')) };
}

test('release signing needs at least one asset', (t) => {
	assert.equal(release(t, policy(), {}, []).error.message, 'No asset to sign.');
});

test('a missing secret fails a provisioned policy', (t) => {
	for (const env of [{}, { UPDATE_SIGNING_KEY: '' }, { UPDATE_SIGNING_KEY: 5 }]) {
		const got = release(t, policy(), env);
		assert.equal(
			got.error.message,
			'UPDATE_SIGNING_KEY is not set, but the update signing policy expects signed assets: ' +
				`no updater would accept this release (${repoPaths.rel('docs.tooling', 'update-signing.md')}).`
		);
		assert.deepEqual(got.lines, []);
	}
});

test('a missing secret only warns for an unprovisioned policy', (t) => {
	const got = release(t, policy({ public_key_spki_base64: '' }), {});
	assert.equal(got.error, undefined);
	assert.deepEqual(got.made, []);
	assert.deepEqual(got.lines, [
		'::warning::UPDATE_SIGNING_KEY is not set and asset_signing.json names no key yet: ' +
			'a.bin, b.bin published without a detached signature.'
	]);
});

test('each asset gets a signature that verifies, and is logged', (t) => {
	const got = release(t, policy(), { UPDATE_SIGNING_KEY: PAIR.privateKeyPem });
	assert.equal(got.error, undefined);
	assert.deepEqual(got.lines, ['signed a.bin.sig', 'signed b.bin.sig']);
	const text = fs.readFileSync(path.join(got.dir, 'b.bin.sig'), 'utf8');
	assert.ok(text.endsWith('\n'));
	assert.equal(
		signing.verifyRecord(PAIR.publicKeySpkiBase64, record('b.bin', 'BB'), text.slice(0, -1)),
		true
	);
});

test('a secret that does not match the published key writes nothing', (t) => {
	const got = release(t, policy(), { UPDATE_SIGNING_KEY: OTHER.privateKeyPem });
	assert.equal(
		got.error.message,
		'UPDATE_SIGNING_KEY does not match public_key_spki_base64 of asset_signing.json: ' +
			'the updaters would refuse every signature.'
	);
	assert.deepEqual(got.made, []);
});

test('signing without a published key warns after the signatures', (t) => {
	const got = release(t, policy({ public_key_spki_base64: '' }), {
		UPDATE_SIGNING_KEY: OTHER.privateKeyPem
	});
	assert.deepEqual(got.lines, ['signed a.bin.sig', 'signed b.bin.sig', UNPROVISIONED]);
});

test('an existing signature is not overwritten', (t) => {
	const dir = tmp(t, { 'a.bin': 'A', 'a.bin.sig': 'old' });
	const env = { UPDATE_SIGNING_KEY: PAIR.privateKeyPem };
	assert.throws(() => signing.releaseSign(policy(), env, [path.join(dir, 'a.bin')], () => {}), {
		code: 'EEXIST'
	});
	const loaded = load('release/update-asset-signature.cjs', { main: false });
	assert.throws(() => loaded.exports.main(['sign', path.join(dir, 'a.bin')], env, policy()), {
		code: 'EEXIST'
	});
});

/** Runs main() with the output captured. */
function main(argv, env = {}, pol = policy()) {
	const loaded = load('release/update-asset-signature.cjs', { main: false });
	const code = loaded.exports.main(argv, env, pol);
	return { ...loaded, code };
}

test('keygen prints a usable pair', () => {
	const got = main(['keygen']);
	assert.equal(got.code, 0);
	const match =
		/^PUBLIC \(asset_signing\.json public_key_spki_base64\):\n(\S+)\nPRIVATE \(the UPDATE_SIGNING_KEY secret\):\n(-----BEGIN PRIVATE KEY-----\n[\s\S]+)$/.exec(
			got.stdout()
		);
	const signature = signing.signRecord(match[2], 'r');
	assert.equal(signing.verifyRecord(match[1], 'r', signature), true);
});

test('sign writes and logs one signature per asset', (t) => {
	const dir = tmp(t, { 'a.bin': 'A' });
	const got = main(['sign', path.join(dir, 'a.bin')], { UPDATE_SIGNING_KEY: PAIR.privateKeyPem });
	assert.equal(got.code, 0);
	assert.deepEqual(got.log, ['signed a.bin.sig']);
	const text = fs.readFileSync(path.join(dir, 'a.bin.sig'), 'utf8');
	assert.equal(
		signing.verifyRecord(PAIR.publicKeySpkiBase64, record('a.bin', 'A'), text.trim()),
		true
	);
	assert.match(text, /=\n$/);
});

test('sign refuses a missing secret or no asset', () => {
	for (const env of [{}, { UPDATE_SIGNING_KEY: '' }, { UPDATE_SIGNING_KEY: 1 }])
		assert.throws(() => main(['sign', 'x'], env), {
			message: 'UPDATE_SIGNING_KEY is not set: a release build needs the signing secret.'
		});
	assert.throws(() => main(['sign'], { UPDATE_SIGNING_KEY: PAIR.privateKeyPem }), {
		message: 'No asset to sign.'
	});
});

test('release-sign runs the release lane with the policy and environment', (t) => {
	const dir = tmp(t, { 'a.bin': 'A' });
	const got = main(['release-sign', path.join(dir, 'a.bin')], {
		UPDATE_SIGNING_KEY: PAIR.privateKeyPem
	});
	assert.equal(got.code, 0);
	assert.deepEqual(got.log, ['signed a.bin.sig']);
});

test('expects-signatures prints yes or no', () => {
	const yes = main(['expects-signatures']);
	assert.deepEqual([yes.code, yes.log], [0, ['yes']]);
	const no = main(['expects-signatures'], {}, policy({ public_key_spki_base64: '' }));
	assert.deepEqual([no.code, no.log], [0, ['no']]);
});

test('verify accepts good signatures and names a bad one', (t) => {
	const dir = tmp(t, { 'a.bin': 'A', 'b.bin': 'B' });
	const a = path.join(dir, 'a.bin');
	const b = path.join(dir, 'b.bin');
	const signature = signing.signRecord(PAIR.privateKeyPem, record('a.bin', 'A'));
	fs.writeFileSync(`${a}.sig`, ` ${signature}\n`);
	fs.writeFileSync(`${b}.sig`, `${signature}\n`);
	const good = main(['verify', PAIR.publicKeySpkiBase64, a]);
	assert.deepEqual([good.code, good.log], [0, ['verified a.bin']]);
	const loaded = load('release/update-asset-signature.cjs', { main: false });
	assert.throws(
		() => loaded.exports.main(['verify', PAIR.publicKeySpkiBase64, a, b], {}, policy()),
		{ message: 'The signature of b.bin does not verify.' }
	);
	assert.deepEqual(loaded.log, ['verified a.bin']);
});

test('verify needs a key and an asset', () => {
	for (const argv of [['verify'], ['verify', 'key'], ['verify', '', 'a']])
		assert.throws(() => main(argv), { message: 'verify needs a public key and assets.' });
});

test('an unknown command prints the usage', () => {
	for (const argv of [[], ['other']]) assert.throws(() => main(argv), { message: USAGE });
});

test('the entry point uses the shared policy and sets the exit code', () => {
	const ok = load('release/update-asset-signature.cjs', { argv: ['expects-signatures'] });
	assert.deepEqual(ok.log, [signing.signaturesExpected(signing.loadPolicy()) ? 'yes' : 'no']);
	assert.equal(ok.proc.exitCode, 0);
	const bad = load('release/update-asset-signature.cjs', { argv: ['other'] });
	assert.equal(bad.proc.exitCode, 1);
	assert.deepEqual(bad.err, [`[ERROR] ${USAGE}`]);
	const keyed = load('release/update-asset-signature.cjs', {
		argv: ['sign', 'x'],
		env: { ...process.env, UPDATE_SIGNING_KEY: '' }
	});
	assert.equal(keyed.proc.exitCode, 1);
	const idle = load('release/update-asset-signature.cjs', { argv: ['other'], main: false });
	assert.equal(idle.proc.exitCode, undefined);
});
