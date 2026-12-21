// tools/test/test-metrics-vault-codec.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Vault Codec Gate
 * DESCRIPTION:
 * Recomputes vault_vectors.json with Node's own crypto, so the corpus the Lua
 * drivers replay on the shared vault codec is right by an implementation that
 * shares no code with them: HMAC-SHA256, the derived MAC key and key id, the
 * version 2 envelope's MAC and the recovery code's Crockford base32 and check
 * group.
 * ==============================================================================
 */
'use strict';

const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..', '..');
const vectors = JSON.parse(
	fs.readFileSync(
		path.join(ROOT, 'apps/ergoptia/_shared/tests/corpus/keystats/vault_vectors.json'),
		'utf8'
	)
);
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
assert.ok(vectors.recovery_refused.length >= 3, 'the corpus keeps its refused codes');

console.log('[OK] The vault corpus matches an independent implementation.');
