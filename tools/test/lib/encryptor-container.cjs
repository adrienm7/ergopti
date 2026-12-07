// tools/test/lib/encryptor-container.cjs

/**
 * ==============================================================================
 * MODULE: Encryptor Container Reference
 * DESCRIPTION:
 * An implementation of the Encryptor container
 * (_shared/apps/data/encryptor/format.json) on Node's own crypto, none of the
 * drivers': the oracle the shared vectors and the conversion tests check the
 * three drivers against.
 *
 * FEATURES & RATIONALE:
 * 1. Every constant comes from the format object the caller passes, so a test
 *    can run the same code with a cheaper iteration count.
 * 2. open() checks the HMAC tag before it decrypts and answers why it refused,
 *    so a test can tell a wrong password the MAC caught from one the CBC
 *    padding caught.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');

/** The 16-byte header that starts a current container. */
function header(format) {
	const iterations = Buffer.alloc(4);
	iterations.writeUInt32BE(format.iterations);
	return Buffer.concat([
		Buffer.from(format.magic, 'latin1'),
		Buffer.from([format.version, format.kdf_id]),
		iterations
	]);
}

/** Derives the AES key and IV, and the HMAC key, from a password and a salt. */
function derive(format, password, salt) {
	const material = crypto.pbkdf2Sync(
		Buffer.from(password, 'utf8'),
		salt,
		format.iterations,
		format.key_bytes + format.iv_bytes,
		format.kdf_digest
	);
	const macKey = crypto
		.createHmac('sha256', material)
		.update(Buffer.concat([Buffer.from(format.mac_key_info, 'latin1'), Buffer.from([1])]))
		.digest();
	return {
		key: material.subarray(0, format.key_bytes),
		iv: material.subarray(format.key_bytes),
		macKey
	};
}

/** The HMAC-SHA256 tag of some bytes. */
function tag(macKey, bytes) {
	return crypto.createHmac('sha256', macKey).update(bytes).digest();
}

/** OpenSSL's enc envelope of a plaintext: magic, salt, AES-256-CBC. */
function envelope(format, secret, salt, plaintext) {
	const cipher = crypto.createCipheriv(format.cipher, secret.key, secret.iv);
	return Buffer.concat([
		Buffer.from(format.envelope_magic, 'latin1'),
		salt,
		cipher.update(plaintext),
		cipher.final()
	]);
}

/**
 * Seals a plaintext into a current container.
 * @param {object} format The shared format.
 * @param {Buffer} plaintext
 * @param {string} password
 * @param {Buffer} salt
 * @returns {Buffer}
 */
function seal(format, plaintext, password, salt) {
	const secret = derive(format, password, salt);
	const signed = Buffer.concat([header(format), envelope(format, secret, salt, plaintext)]);
	return Buffer.concat([signed, tag(secret.macKey, signed)]);
}

/**
 * Seals a plaintext into the former, unauthenticated container.
 * @returns {Buffer}
 */
function sealLegacy(format, plaintext, password, salt) {
	return envelope(format, derive(format, password, salt), salt, plaintext);
}

/**
 * Which container some bytes are.
 * @returns {'current'|'legacy'|'foreign'}
 */
function kind(format, bytes) {
	const head = header(format);
	if (bytes.length >= head.length && bytes.subarray(0, head.length).equals(head)) return 'current';
	const legacy = Buffer.from(format.envelope_magic, 'latin1');
	if (bytes.length >= legacy.length && bytes.subarray(0, legacy.length).equals(legacy))
		return 'legacy';
	return 'foreign';
}

/** Decrypts an envelope, answering null when the CBC padding is invalid. */
function openEnvelope(format, secret, body) {
	if (body.length === 0 || body.length % format.iv_bytes !== 0) return null;
	const decipher = crypto.createDecipheriv(format.cipher, secret.key, secret.iv);
	try {
		return Buffer.concat([decipher.update(body), decipher.final()]);
	} catch {
		return null;
	}
}

/**
 * Opens a current or legacy container.
 * @returns {{ plaintext: Buffer|null, kind: string, refused: string|null }}
 *   refused is 'foreign', 'truncated', 'mac' (the tag disagreed) or 'padding'.
 */
function open(format, bytes, password) {
	const which = kind(format, bytes);
	if (which === 'foreign') return { plaintext: null, kind: which, refused: 'foreign' };
	const magic = format.envelope_magic.length;
	if (which === 'legacy') {
		const salt = bytes.subarray(magic, magic + format.salt_bytes);
		if (salt.length !== format.salt_bytes)
			return { plaintext: null, kind: which, refused: 'truncated' };
		const plaintext = openEnvelope(
			format,
			derive(format, password, salt),
			bytes.subarray(magic + format.salt_bytes)
		);
		return { plaintext, kind: which, refused: plaintext ? null : 'padding' };
	}
	const start = header(format).length;
	const minimum = start + magic + format.salt_bytes + format.iv_bytes + format.mac_bytes;
	const body = bytes.length - start - magic - format.salt_bytes - format.mac_bytes;
	if (
		bytes.length < minimum ||
		body % format.iv_bytes !== 0 ||
		!bytes.subarray(start, start + magic).equals(Buffer.from(format.envelope_magic, 'latin1'))
	)
		return { plaintext: null, kind: which, refused: 'truncated' };
	const salt = bytes.subarray(start + magic, start + magic + format.salt_bytes);
	const secret = derive(format, password, salt);
	const signed = bytes.subarray(0, bytes.length - format.mac_bytes);
	if (!crypto.timingSafeEqual(tag(secret.macKey, signed), bytes.subarray(signed.length)))
		return { plaintext: null, kind: which, refused: 'mac' };
	const plaintext = openEnvelope(
		format,
		secret,
		signed.subarray(start + magic + format.salt_bytes)
	);
	return { plaintext, kind: which, refused: plaintext ? null : 'padding' };
}

/**
 * Whether a password would pass the CBC padding check of a container's
 * envelope, the only check the former container had.
 */
function passesPadding(format, bytes, password) {
	const start = kind(format, bytes) === 'current' ? header(format).length : 0;
	const end = start === 0 ? bytes.length : bytes.length - format.mac_bytes;
	const magic = format.envelope_magic.length;
	const salt = bytes.subarray(start + magic, start + magic + format.salt_bytes);
	return (
		openEnvelope(
			format,
			derive(format, password, salt),
			bytes.subarray(start + magic + format.salt_bytes, end)
		) !== null
	);
}

module.exports = { header, derive, seal, sealLegacy, kind, open, passesPadding };
