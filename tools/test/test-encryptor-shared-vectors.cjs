// tools/test/test-encryptor-shared-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Encryptor Shared Vectors
 * DESCRIPTION:
 * Pins the Encryptor container that every driver reads and writes
 * (_shared/apps/data/encryptor/format.json) to its vectors
 * (_shared/tests/corpus/encryptor/vectors.json). Node's own crypto
 * (lib/encryptor-container.cjs) opens each current and former container and,
 * with the same salt, seals it back byte for byte, so the vectors are checked
 * by an implementation that is none of the drivers'. A wrong password is
 * always refused: the vectors' crafted one passes the CBC padding and the tag
 * refuses it, as it refuses every one of many wrong passwords and every
 * changed byte. The macOS conversion helper then opens every vector with the
 * system OpenSSL and writes a container Node opens, and each driver's source
 * is held to the format's constants: a driver that changed its iteration
 * count, cipher or header would write files the other two cannot open.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Container = require('./lib/encryptor-container.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '../..');
const plus = path.join(root, 'static/ergopti_plus');
const format = JSON.parse(
	fs.readFileSync(path.join(plus, '_shared/apps/data/encryptor/format.json'), 'utf8')
);
const vectors = JSON.parse(
	fs.readFileSync(path.join(plus, '_shared/tests/corpus/encryptor/vectors.json'), 'utf8')
);
const macosHelper = path.join(
	plus,
	'macos/apps/Encryptor.app/Contents/Resources/encryptor_convert.sh'
);
const macosScript = path.join(
	plus,
	'macos/apps/Encryptor.app/Contents/Resources/Scripts/main.applescript'
);

let failed = 0;
/** Runs one scenario and reports it. */
function scenario(name, body) {
	try {
		body();
		console.log(`ok Encryptor vectors ${name}`);
	} catch (error) {
		failed += 1;
		console.error(`FAIL Encryptor vectors ${name}: ${error.message}`);
	}
}

/** The format with a cheap iteration count, for loops over many passwords. */
const cheap = { ...format, iterations: 1000 };

/**
 * The destination rule of main.applescript, written once here as the oracle
 * the name vectors are checked against (AppleScript's `ends with` ignores case).
 */
function destination(source) {
	const ext = format.encrypted_extension;
	if (!source.toLowerCase().endsWith(ext)) return { mode: 'encrypt', destination: source + ext };
	const stripped = source.slice(0, -ext.length);
	if (stripped === '' || stripped.endsWith('/') || stripped.endsWith('\\')) {
		return { mode: 'decrypt', destination: source + format.decrypted_fallback_suffix };
	}
	return { mode: 'decrypt', destination: stripped };
}

scenario("(encryptor-format-is-authenticated) the format tags OpenSSL's enc envelope", () => {
	assert.equal(format.magic, 'ErgoptiEnc');
	assert.equal(format.version, 2);
	assert.equal(format.kdf_id, 1);
	assert.equal(format.envelope_magic, 'Salted__');
	assert.equal(format.salt_bytes, 8);
	assert.equal(format.cipher, 'aes-256-cbc');
	assert.equal(format.key_bytes, 32);
	assert.equal(format.iv_bytes, 16);
	assert.equal(format.mac, 'hmac-sha256');
	assert.equal(format.mac_bytes, 32);
	assert.ok(Number.isInteger(format.iterations) && format.iterations >= 600000);
	assert.equal(Container.header(format).toString('hex'), '4572676f707469456e630201000927c0');
	assert.ok(vectors.containers.length >= 4, 'too few container vectors');
	assert.equal(vectors.legacy_containers.length, vectors.containers.length);
});

for (const vector of vectors.containers) {
	scenario(
		`(encryptor-vector-${vector.id}) Node crypto opens and re-seals it byte for byte`,
		() => {
			const container = Buffer.from(vector.container_hex, 'hex');
			assert.equal(Container.kind(format, container), 'current');
			const opened = Container.open(format, container, vector.password);
			assert.equal(opened.refused, null);
			assert.equal(opened.plaintext.toString('hex'), vector.plaintext_hex);
			const again = Container.seal(
				format,
				Buffer.from(vector.plaintext_hex, 'hex'),
				vector.password,
				Buffer.from(vector.salt_hex, 'hex')
			);
			assert.equal(again.toString('hex'), vector.container_hex);
		}
	);
}

for (const vector of vectors.legacy_containers) {
	scenario(
		`(encryptor-legacy-vector-${vector.id}) the former container still opens and is the inner envelope`,
		() => {
			const container = Buffer.from(vector.container_hex, 'hex');
			assert.equal(Container.kind(format, container), 'legacy');
			const opened = Container.open(format, container, vector.password);
			assert.equal(opened.plaintext.toString('hex'), vector.plaintext_hex);
			const current = vectors.containers.find((other) => other.id === vector.id);
			assert.ok(
				current.container_hex.includes(vector.container_hex),
				'the current container embeds the same envelope'
			);
		}
	);
}

scenario(
	'(encryptor-wrong-password-fails) a wrong password is refused, not decoded to garbage',
	() => {
		const container = Buffer.from(vectors.containers[0].container_hex, 'hex');
		assert.equal(Container.open(format, container, vectors.wrong_password).plaintext, null);
	}
);

scenario(
	'(encryptor-wrong-password-always-refused) the crafted password passes the padding and the tag refuses it',
	() => {
		const index = vectors.padding_container;
		const password = vectors.padding_wrong_password;
		const current = Buffer.from(vectors.containers[index].container_hex, 'hex');
		const legacy = Buffer.from(vectors.legacy_containers[index].container_hex, 'hex');
		assert.notEqual(password, vectors.containers[index].password);
		assert.ok(
			Container.passesPadding(format, current, password),
			'the CBC padding lets it through'
		);
		assert.deepEqual(
			Container.open(format, legacy, password),
			{
				plaintext: Buffer.from(vectors.padding_legacy_plaintext_hex, 'hex'),
				kind: 'legacy',
				refused: null
			},
			'the former container decoded garbage'
		);
		assert.deepEqual(Container.open(format, current, password), {
			plaintext: null,
			kind: 'current',
			refused: 'mac'
		});
	}
);

scenario(
	'(encryptor-wrong-password-always-refused) every one of many wrong passwords is refused',
	() => {
		const plaintext = Buffer.from('the same plaintext, two blocks long');
		const sealed = Container.seal(
			cheap,
			plaintext,
			'right',
			Buffer.from('0011223344556677', 'hex')
		);
		let paddingPassed = 0;
		for (let index = 0; index < 4096; index += 1) {
			const password = `wrong-${index}`;
			if (Container.passesPadding(cheap, sealed, password)) paddingPassed += 1;
			assert.equal(Container.open(cheap, sealed, password).plaintext, null, password);
		}
		// Deterministic: the passwords and the salt are fixed. About 1 in 256
		// passes the padding, so the tag is what refused these.
		assert.ok(paddingPassed > 4, `only ${paddingPassed} passed the padding`);
		assert.deepEqual(Container.open(cheap, sealed, 'right').plaintext, plaintext);
	}
);

scenario(
	'(encryptor-wrong-password-always-refused) every changed byte and every truncation is refused',
	() => {
		const sealed = Container.seal(cheap, Buffer.from('tamper'), 'pw', Buffer.alloc(8, 7));
		for (let offset = 0; offset < sealed.length; offset += 1) {
			const changed = Buffer.from(sealed);
			changed[offset] ^= 0x01;
			assert.equal(Container.open(cheap, changed, 'pw').plaintext, null, `byte ${offset}`);
		}
		for (let length = 0; length < sealed.length; length += 1) {
			assert.equal(
				Container.open(cheap, sealed.subarray(0, length), 'pw').plaintext,
				null,
				`length ${length}`
			);
		}
	}
);

scenario('(encryptor-destination-names) the name vectors follow the AppleScript rule', () => {
	for (const name of vectors.names) {
		assert.deepEqual(
			destination(name.source),
			{ mode: name.mode, destination: name.destination },
			name.source
		);
	}
	const code = fs.readFileSync(macosScript, 'utf8');
	assert.match(code, /set is_decrypt to \(file_path ends with "\.enc"\)/);
	assert.match(code, /set dest_path to file_path & "\.enc"/);
	assert.match(code, /set dest_path to file_path & "_decrypted"/);
});

scenario(
	'(encryptor-macos-helper-follows-format) encryptor_convert.sh runs the declared cipher, header and tag key',
	() => {
		const code = fs.readFileSync(macosHelper, 'utf8');
		assert.ok(code.includes(`\nITERATIONS=${format.iterations}\n`), 'the iteration count');
		assert.ok(
			code.includes(
				`-${format.cipher} -${format.kdf} -iter "$ITERATIONS" -md ${format.kdf_digest} -p`
			),
			'the macOS helper no longer runs the shared cipher, KDF and digest'
		);
		const magic = Buffer.from(
			format.magic + String.fromCharCode(format.version, format.kdf_id),
			'latin1'
		);
		assert.ok(
			code.includes(`HEADER_HEX=$(printf '${magic.toString('hex')}%08x' "$ITERATIONS")`),
			'the header'
		);
		assert.ok(
			code.includes(
				`ENVELOPE_HEX=${Buffer.from(format.envelope_magic, 'latin1').toString('hex')} `
			),
			'the envelope magic'
		);
		assert.ok(
			code.includes(
				`MAC_INFO_HEX=${Buffer.from(format.mac_key_info + '\u0001', 'latin1').toString('hex')}\n`
			),
			'the tag key info'
		);
		for (const [name, value] of [
			['HEADER_BYTES', Container.header(format).length],
			['ENVELOPE_BYTES', format.envelope_magic.length],
			['SALT_BYTES', format.salt_bytes],
			['BLOCK_BYTES', format.iv_bytes],
			['MAC_BYTES', format.mac_bytes]
		])
			assert.ok(code.includes(`\n${name}=${value}\n`), name);
	}
);

scenario(
	'(encryptor-linux-reads-format) the Linux Encryptor reads every constant from the format',
	() => {
		const code = fs.readFileSync(path.join(plus, 'linux/apps/encryptor_core.lua'), 'utf8');
		assert.ok(
			code.includes('shared("apps/data/encryptor/format.json")'),
			'Linux no longer reads the format'
		);
		for (const literal of [
			String(format.iterations),
			format.cipher,
			'".enc"',
			format.magic,
			format.envelope_magic,
			format.mac_key_info
		]) {
			assert.ok(!code.includes(literal), 'Linux repeats the format constant ' + literal);
		}
	}
);

scenario(
	'(encryptor-windows-reads-format) the Windows Encryptor reads every constant from the format',
	() => {
		const code = fs.readFileSync(path.join(plus, 'windows/apps/encryptor_core.ahk'), 'utf8');
		assert.ok(
			code.includes('\\data\\encryptor\\format.json'),
			'Windows no longer reads the format'
		);
		for (const key of [
			'iterations',
			'salt_bytes',
			'key_bytes',
			'iv_bytes',
			'magic',
			'version',
			'kdf_id',
			'envelope_magic',
			'mac_bytes',
			'mac_key_info',
			'encrypted_extension'
		])
			assert.ok(code.includes(`Envelope["${key}"]`), 'Windows no longer reads ' + key);
		assert.ok(!code.includes(String(format.iterations)), 'Windows repeats the iteration count');
		assert.ok(
			!/DllCall\(/.test(code),
			'the Windows Encryptor core calls the OS outside its adapter'
		);
	}
);

const openssl = spawnSync('/bin/sh', ['-c', 'command -v openssl'], { encoding: 'utf8' });
if (process.platform !== 'win32' && openssl.status === 0) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-encryptor-vectors-'));
	try {
		const run = (...args) => spawnSync('/bin/sh', [macosHelper, ...args], { encoding: 'utf8' });
		const passwordFile = (name, secret) => {
			const file = path.join(work, name);
			fs.writeFileSync(file, secret, { mode: 0o600 });
			return file;
		};
		for (const group of ['containers', 'legacy_containers']) {
			for (const vector of vectors[group]) {
				scenario(
					`(encryptor-macos-decrypts-${vector.id}) the macOS helper opens the shared ${group}`,
					() => {
						const input = path.join(work, `${group}-${vector.id}.enc`);
						const output = path.join(work, `${group}-${vector.id}.out`);
						fs.writeFileSync(input, Buffer.from(vector.container_hex, 'hex'));
						const done = run(
							'decrypt',
							input,
							output,
							passwordFile(`${vector.id}.pw`, vector.password)
						);
						assert.equal(done.status, 0, done.stderr);
						assert.equal(fs.readFileSync(output).toString('hex'), vector.plaintext_hex);
					}
				);
			}
		}
		scenario(
			'(encryptor-wrong-password-always-refused) the macOS helper refuses the crafted password and writes nothing',
			() => {
				const index = vectors.padding_container;
				const input = path.join(work, 'crafted.enc');
				const output = path.join(work, 'crafted');
				fs.writeFileSync(input, Buffer.from(vectors.containers[index].container_hex, 'hex'));
				const password = passwordFile('crafted.pw', vectors.padding_wrong_password);
				const before = fs.readdirSync(work).sort();
				const done = run('decrypt', input, output, password);
				assert.equal(done.status, 1, done.stderr);
				assert.equal(fs.existsSync(output), false, 'no output');
				assert.deepEqual(fs.readdirSync(work).sort(), before, 'no stage is left');
			}
		);
		scenario('(encryptor-macos-seals-current) Node opens what the macOS helper writes', () => {
			const clear = path.join(work, 'note.bin');
			const plaintext = Buffer.from('Bonjour ✓\u0000ÿ', 'utf8');
			fs.writeFileSync(clear, plaintext);
			const done = run('encrypt', clear, `${clear}.enc`, passwordFile('note.pw', 'pässwörd'));
			assert.equal(done.status, 0, done.stderr);
			const sealed = fs.readFileSync(`${clear}.enc`);
			assert.equal(Container.kind(format, sealed), 'current');
			assert.deepEqual(Container.open(format, sealed, 'pässwörd').plaintext, plaintext);
		});
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
} else {
	console.log('skip Encryptor vectors macOS helper run: no POSIX openssl on this host');
}

if (failed > 0) {
	console.error(`${failed} Encryptor vector check(s) failed.`);
	process.exit(1);
}
console.log('All Encryptor vector checks passed.');
