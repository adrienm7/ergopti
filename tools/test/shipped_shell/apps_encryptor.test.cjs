// tools/test/shipped_shell/apps_encryptor.test.cjs

/**
 * ==============================================================================
 * MODULE: Encryptor Conversion Refusals
 * DESCRIPTION:
 * encryptor_convert.sh when something goes wrong at each of its steps: it says
 * what, with its own status, leaves no half file beside the output, and keeps the
 * file that was to be replaced byte for byte.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantApp } = require('./lib/apps_world.cjs');

linuxOnly('Encryptor Conversion Refusals');

const cases = openCases('encryptor conversion refusals');
const { check, plant, finish } = cases;
const said = (text) => `encryptor_convert.sh: ${text}\n`;
const SCRIPT = 'encryptor_convert.sh';
const WRONG = said('wrong password or corrupted file');

/** A clear file, its sealed form, and what stands where the result goes. */
function plantEncryptor() {
	const at = plantApp(cases, 'Encryptor', [SCRIPT]);
	fs.rmSync(path.join(at.tools, 'cat'));
	const folder = path.join(at.home, 'documents');
	at.clear = path.join(folder, 'clear.txt');
	at.sealed = path.join(folder, 'clear.txt.enc');
	at.output = path.join(folder, 'result');
	at.password = path.join(at.base, 'password');
	plant(at.clear, 'confidential\n');
	plant(at.password, 'the secret');
	at.convert = (mode, input, output = at.output, env = {}) => {
		const { status, stdout, stderr } = at.run(SCRIPT, [mode, input, output, at.password], {
			env,
			shell: '/bin/sh'
		});
		return [status, stdout, stderr];
	};
	at.seal = () => assert.deepEqual(at.convert('encrypt', at.clear, at.sealed), [0, '', '']);
	/** Seals in the former container. */
	at.sealFormer = () => {
		const { spawnSync } = require('node:child_process');
		const words = ['enc', '-e', '-aes-256-cbc', '-pbkdf2', '-iter', '600000', '-md', 'sha256'];
		const run = spawnSync('/usr/bin/openssl', [
			...words,
			'-in',
			at.clear,
			'-out',
			at.sealed,
			'-pass',
			`file:${at.password}`
		]);
		assert.equal(run.status, 0);
	};
	return at;
}

function usage() {
	check('a wrong call is explained', () => {
		const at = plantEncryptor();
		const USAGE = 'usage: encryptor_convert.sh encrypt|decrypt INPUT OUTPUT PASSWORD_FILE\n';
		for (const args of [
			[],
			['encrypt', at.clear, at.output],
			['encrypt', at.clear, at.output, at.password, 'x']
		]) {
			const run = at.run(SCRIPT, args, { shell: '/bin/sh' });
			assert.deepEqual([run.status, run.stderr], [64, USAGE]);
		}
		assert.deepEqual(at.convert('other', at.clear), [64, '', said("unknown mode 'other'")]);
		fs.rmSync(at.password);
		assert.deepEqual(at.convert('encrypt', at.clear), [66, '', said('password file not found')]);
		assert.ok(!fs.existsSync(at.output));
	});
}

const refused = (name, mode, arrange, status, stderr, make = 'seal') =>
	check(name, () => {
		const at = plantEncryptor();
		if (mode === 'decrypt') at[make]();
		if (status !== 65) plant(at.output, 'valuable\n');
		arrange(at);
		const before = at.files();
		const run = at.convert(mode, mode === 'decrypt' ? at.sealed : at.clear);
		assert.deepEqual([run[0], run[1]], [status, '']);
		if (stderr instanceof RegExp) assert.match(run[2], stderr);
		else assert.equal(run[2], stderr);
		assert.deepEqual(at.files(), before);
	});
const call =
	(program, number, script = 'exit 1') =>
	(at) => {
		at.stub(program);
		at.hook(program, script, number);
	};
const cut = (bytes) => (at) => fs.truncateSync(at.sealed, fs.statSync(at.sealed).size - bytes);

/** Every refusal keeps the folder as it was. */
function fileRefusals() {
	const NO_STAGE = said('cannot create a stage next to the output');
	refused(
		'a folder in the place of the result is refused',
		'encrypt',
		(at) => {
			fs.rmSync(at.output);
			plant(path.join(at.output, 'keep'));
		},
		73,
		said('the output is a folder')
	);
	refused(
		'a file that cannot be read is refused',
		'encrypt',
		(at) => fs.rmSync(at.clear),
		1,
		/clear\.txt: No such file/
	);
	refused(
		'a file of nobody is refused',
		'decrypt',
		(at) => fs.writeFileSync(at.sealed, 'x'.repeat(100)),
		1,
		said('not an Encryptor file')
	);
	refused(
		'an empty file is refused',
		'decrypt',
		(at) => fs.writeFileSync(at.sealed, ''),
		1,
		said('not an Encryptor file')
	);
	refused(
		'a folder that takes no first file is refused',
		'encrypt',
		call('mktemp', 1),
		73,
		NO_STAGE
	);
	refused(
		'a folder that takes no second file is refused',
		'encrypt',
		call('mktemp', 2),
		73,
		NO_STAGE
	);
	refused(
		'a folder that takes no file is refused for a decryption',
		'decrypt',
		call('mktemp', 1),
		73,
		NO_STAGE
	);
	refused(
		'an encryption that fails is told',
		'encrypt',
		call('openssl', 1),
		1,
		said('OpenSSL could not encrypt')
	);
	refused(
		'an encryption that tells no key is refused',
		'encrypt',
		call('openssl', 1, 'openssl "$@" > /dev/null; exit 0'),
		1,
		said('OpenSSL printed no key')
	);
}

function containerRefusals() {
	for (const [name, answer] of [
		['a short key', `echo "key=${'A'.repeat(63)}"; echo "iv =${'B'.repeat(32)}"`],
		['a short start', `echo "key=${'A'.repeat(64)}"; echo "iv =${'B'.repeat(31)}"`]
	])
		refused(
			`an encryption that tells ${name} is refused`,
			'encrypt',
			call('openssl', 1, `openssl "$@" > /dev/null; ${answer}; exit 0`),
			1,
			said('OpenSSL printed no key')
		);
	refused(
		'a container that cannot be copied is refused',
		'encrypt',
		(at) => at.stub('cat', 'case "$1" in */.result.*) exit 1 ;; esac; exec cat "$@"'),
		1,
		said('the container could not be written')
	);
	refused(
		'a tag that cannot be computed is refused',
		'encrypt',
		(at) => {
			at.stub('openssl');
			for (const number of [2, 3, 4, 5]) at.hook('openssl', 'exit 0', number);
		},
		1,
		said('the tag could not be computed')
	);
	refused(
		'a container that does not verify is refused',
		'encrypt',
		call('openssl', 7, 'cat > /dev/null; head -c 32 /dev/zero; exit 0'),
		1,
		said('the container does not verify')
	);
	refused(
		'a container whose size cannot be read again is refused',
		'encrypt',
		call('wc', 2),
		1,
		said('the container does not verify')
	);
	refused(
		'a file cut within a block is refused',
		'decrypt',
		cut(1),
		1,
		said('the file is truncated')
	);
	refused(
		'a file without a block is refused',
		'decrypt',
		cut(16),
		1,
		said('the file is truncated')
	);
	check('a file cut of a whole block is refused by its tag', () => {
		const at = plantEncryptor();
		plant(at.clear, 'x'.repeat(40));
		at.seal();
		cut(16)(at);
		const [status, , stderr] = at.convert('decrypt', at.sealed);
		assert.equal(status, 1);
		assert.ok(stderr.endsWith(WRONG));
		assert.ok(!fs.existsSync(at.output));
	});
	refused(
		'another password is refused',
		'decrypt',
		(at) => fs.writeFileSync(at.password, 'other'),
		1,
		/wrong password or corrupted file\n$/
	);
}

function decryptionRefusals() {
	for (const [name, place] of [
		['its tag', -1],
		['its content', -40],
		['its salt', 26]
	])
		refused(
			`a file changed in ${name} is refused`,
			'decrypt',
			(at) => {
				const bytes = fs.readFileSync(at.sealed);
				bytes[place < 0 ? bytes.length + place : place] ^= 1;
				fs.writeFileSync(at.sealed, bytes);
			},
			1,
			/wrong password or corrupted file\n$/
		);
	refused(
		'a decryption that tells no key is refused',
		'decrypt',
		call('openssl', 1, 'cat > /dev/null; echo clear > "$4"; exit 0'),
		1,
		said('OpenSSL printed no key')
	);
	check('another password is refused for a former file', () => {
		const at = plantEncryptor();
		at.sealFormer();
		fs.writeFileSync(at.password, 'other');
		const before = at.files();
		const [status, , stderr] = at.convert('decrypt', at.sealed);
		assert.equal(status, 1);
		assert.ok(stderr.endsWith(WRONG));
		assert.deepEqual(at.files(), before);
	});
	refused(
		'a former file never replaces a file',
		'decrypt',
		(at) => plant(at.output, 'valuable\n'),
		65,
		said('a former-container file never replaces an existing file'),
		'sealFormer'
	);
	check('a file that comes during the decryption of a former one is kept', () => {
		const at = plantEncryptor();
		at.sealFormer();
		at.stub('openssl');
		at.hook('openssl', `echo valuable > '${at.output}'`);
		assert.deepEqual(at.convert('decrypt', at.sealed), [
			65,
			'',
			said('a former-container file never replaces an existing file')
		]);
		assert.equal(fs.readFileSync(at.output, 'utf8'), 'valuable\n');
		assert.equal(fs.readdirSync(path.dirname(at.output)).length, 3);
	});
	for (const program of ['chmod', 'mv'])
		for (const mode of ['encrypt', 'decrypt'])
			refused(
				`a result ${program} does not publish is told (${mode})`,
				mode,
				(at) => at.stub(program, 'exit 1'),
				74,
				said('cannot publish the converted file')
			);
}

function results() {
	check('a result replaces the file it was asked to, with the rights of a new one', () => {
		const at = plantEncryptor();
		at.seal();
		assert.equal(fs.statSync(at.sealed).mode & 0o777, 0o644);
		plant(at.output, 'earlier\n', 0o600);
		assert.deepEqual(at.convert('decrypt', at.sealed), [0, '', '']);
		assert.equal(fs.readFileSync(at.output, 'utf8'), 'confidential\n');
		assert.equal(fs.statSync(at.output).mode & 0o777, 0o644);
		assert.deepEqual(fs.readdirSync(path.dirname(at.output)).sort(), [
			'clear.txt',
			'clear.txt.enc',
			'result'
		]);
	});
	check('an empty file goes there and back', () => {
		const at = plantEncryptor();
		plant(at.clear, '');
		at.seal();
		assert.deepEqual(at.convert('decrypt', at.sealed), [0, '', '']);
		assert.equal(fs.readFileSync(at.output, 'utf8'), '');
	});
	check('a former file opens where nothing is', () => {
		const at = plantEncryptor();
		at.sealFormer();
		assert.deepEqual(at.convert('decrypt', at.sealed), [0, '', '']);
		assert.equal(fs.readFileSync(at.output, 'utf8'), 'confidential\n');
	});
}

try {
	usage();
	fileRefusals();
	containerRefusals();
	decryptionRefusals();
	results();
} finally {
	finish();
}
