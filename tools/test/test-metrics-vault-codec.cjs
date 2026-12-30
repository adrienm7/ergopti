// tools/test/test-metrics-vault-codec.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Vault Codec Gate
 * DESCRIPTION:
 * Recomputes vault_vectors.json with Node's own crypto, so the corpus the Lua
 * drivers replay on the shared vault codec is right by an implementation that
 * shares no code with them: HMAC-SHA256, the derived MAC key and key id, the
 * version 2 envelope's MAC, the recovery code's Crockford base32 and check
 * group, the AES-256-CBC of sealed values, a whole vault file opened with its
 * recovery code and with a device key, and the backup file of
 * backup_vectors.json opened with its password and with the folder key.
 * ==============================================================================
 */
'use strict';

const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const { shared } = require('../lib/paths.cjs');

const vectors = JSON.parse(
	fs.readFileSync(shared('tests', 'corpus', 'keystats', 'vault_vectors.json'), 'utf8')
);
const CONTEXT = 'ergopti-backup-password:';
const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

const hmac = (key, message) => crypto.createHmac('sha256', key).update(message).digest();
const hex = (value) => Buffer.from(value, 'hex');

/** Crockford base32, most significant bit first, unpadded. */
function base32(raw) {
	let bits = [...raw].map((byte) => byte.toString(2).padStart(8, '0')).join('');
	if (bits.length % 5) bits = bits.padEnd(bits.length + 5 - (bits.length % 5), '0');
	let out = '';
	for (let index = 0; index < bits.length; index += 5)
		out += ALPHABET[parseInt(bits.slice(index, index + 5), 2)];
	return out;
}

assert.strictEqual(vectors.marker, 'ergopti-enc-v2');
for (const vector of vectors.hmac)
	assert.strictEqual(hmac(hex(vector.key), hex(vector.message)).toString('hex'), vector.mac);
for (const vector of vectors.keys) {
	const key = hex(vector.data_key);
	assert.strictEqual(hmac(key, 'ergopti-vault-mac-v1').toString('hex'), vector.mac_key);
	assert.strictEqual(
		hmac(key, 'ergopti-vault-key-id-v1').toString('hex').slice(0, 16),
		vector.key_id
	);
}
for (const vector of vectors.envelopes) {
	const macKey = hmac(hex(vector.data_key), 'ergopti-vault-mac-v1');
	const body = [vectors.marker, vector.key_id, vector.iv_hex, vector.ciphertext_b64].join(':');
	assert.strictEqual(`${body}:${hmac(macKey, body).toString('hex')}`, vector.envelope);
}
for (const vector of vectors.recovery) {
	const secret = hex(vector.secret);
	const check = crypto
		.createHash('sha256')
		.update(Buffer.concat([Buffer.from('ergopti-recovery-check-v1'), secret]))
		.digest()
		.subarray(0, 3);
	const text = base32(secret) + base32(check).slice(0, 4);
	assert.strictEqual(text.match(/.{4}/g).join('-'), vector.code);
}

const keyId = (key) => hmac(key, 'ergopti-vault-key-id-v1').toString('hex').slice(0, 16);

/** Checks an envelope's key id and MAC, then decrypts it. */
function unseal(key, envelope) {
	const [marker, id, iv, payload, mac] = envelope.split(':');
	assert.strictEqual(marker, vectors.marker);
	assert.strictEqual(id, keyId(key));
	const body = [marker, id, iv, payload].join(':');
	assert.strictEqual(hmac(hmac(key, 'ergopti-vault-mac-v1'), body).toString('hex'), mac);
	const decipher = crypto.createDecipheriv('aes-256-cbc', key, hex(iv));
	return Buffer.concat([decipher.update(Buffer.from(payload, 'base64')), decipher.final()]);
}

assert.ok(vectors.sealed.length >= 4, 'the corpus keeps its sealed values');
for (const vector of vectors.sealed)
	assert.strictEqual(
		unseal(hex(vector.data_key), vector.envelope).toString('utf8'),
		vector.plaintext
	);

const file = vectors.vault_file;
const line = (kind) =>
	file.text
		.split('\n')
		.find((entry) => entry.startsWith(`${kind}:`))
		.split(':');
const folderKey = hex(file.folder_key);
const [, salt, iterations, ...recovery] = line('recovery');
const code = vectors.recovery.find((entry) => entry.code === file.recovery_code);
const wrapping = crypto.pbkdf2Sync(hex(code.secret), hex(salt), Number(iterations), 32, 'sha256');
assert.strictEqual(line('folder')[1], keyId(folderKey));
assert.strictEqual(unseal(wrapping, recovery.join(':')).toString(), file.folder_key);
assert.strictEqual(line('device')[1], keyId(hex(file.device_key)));
assert.strictEqual(
	unseal(hex(file.device_key), line('device').slice(2).join(':')).toString(),
	file.folder_key
);
assert.strictEqual(line('former')[1], keyId(hex(file.former_key)));
assert.strictEqual(
	unseal(hmac(folderKey, 'ergopti-vault-former-v1'), line('former').slice(2).join(':')).toString(),
	file.former_key
);

const backup = JSON.parse(
	fs.readFileSync(shared('tests', 'corpus', 'backup', 'backup_vectors.json'), 'utf8')
);
const backupFile = Buffer.from(backup.file_base64, 'base64');
const headerEnd = backupFile.indexOf('\n\n') + 2;
const headerLines = backupFile
	.subarray(0, headerEnd - 2)
	.toString()
	.split('\n');
const payload = backupFile.subarray(headerEnd);
assert.strictEqual(headerLines[0], 'ergopti-backup-v1');
assert.ok(!headerLines.some((entry) => entry.startsWith('device:')), 'no device line travels');
const backupLine = (kind) => headerLines.find((entry) => entry.startsWith(`${kind}:`)).split(':');
const [, passwordSalt, rounds, ...wrapped] = backupLine('password');
const chosen = crypto.createHash('sha256').update(`${CONTEXT}${backup.password}`).digest('hex');
const fileKey = unseal(
	crypto.pbkdf2Sync(chosen, hex(passwordSalt), Number(rounds), 32, 'sha256'),
	wrapped.join(':')
).toString();
assert.strictEqual(
	unseal(hex(backup.folder_key), backupLine('vault').slice(1).join(':')).toString(),
	fileKey,
	'the password and the folder key open the same file'
);
const note = JSON.parse(unseal(hex(fileKey), backupLine('note').slice(1).join(':')).toString());
assert.deepStrictEqual(note, backup.note);
assert.strictEqual(note.bytes, payload.length);
assert.strictEqual(crypto.createHash('sha256').update(payload).digest('hex'), note.sha256);
assert.strictEqual(payload.subarray(0, 8).toString(), 'Salted__');
// openssl's own derivation: SHA-256 of the previous block, the password and the salt
const secret = Buffer.concat([Buffer.from(note.password), payload.subarray(8, 16)]);
const first = crypto.createHash('sha256').update(secret).digest();
const second = crypto.createHash('sha256').update(first).update(secret).digest();
const material = Buffer.concat([first, second.subarray(0, 16)]);
const opener = crypto.createDecipheriv(
	'aes-256-cbc',
	material.subarray(0, 32),
	material.subarray(32)
);
const archive = require('zlib')
	.gunzipSync(Buffer.concat([opener.update(payload.subarray(16)), opener.final()]))
	.toString('latin1');
for (const part of [`by_device/${backup.device}/data.sql`, backup.data_sql, backup.words])
	assert.ok(archive.includes(part), part);

assert.ok(vectors.recovery_refused.length >= 3, 'the corpus keeps its refused codes');

console.log('[OK] The vault corpus matches an independent implementation.');
