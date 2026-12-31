// tools/test/test_encryptor_conversion_refusals.cjs

/**
 * ==============================================================================
 * MODULE: What The Encryptor Refuses, And What It Leaves Behind
 * DESCRIPTION:
 * Runs the shipped encryptor_convert.sh where a step goes wrong: a folder that
 * cannot be written, an OpenSSL that fails or prints no key, a file cut short, a
 * destination that appears meanwhile, a conversion that is stopped.
 *
 * FEATURES & RATIONALE:
 * 1. test-encryptor-convert.cjs proves the real cipher and its slow key
 *    derivation. Here the encryption is a copy with a fixed key, so each refusal
 *    takes no time; the tag still comes from the real openssl.
 * 2. Every refusal is held to the same three facts: its status, its sentence,
 *    and a folder that holds what it held before.
 *
 * ROOT CAUSE ENCODED (encryptor-stopped-leaves-stage): a conversion that is
 * stopped, by a log-out for instance, left its hidden stage beside the output.
 * While decrypting, that stage is the clear text of the user's file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { findProgram, quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The Encryptor helper is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const HELPER = repoPaths.abs(
	'ergoptia.macos',
	'apps/Encryptor.app/Contents/Resources/encryptor_convert.sh'
);
const HEADER = Buffer.from('4572676f707469456e630201000927c0', 'hex');
const TAG_BYTES = 32;
const TEXT = 'the clear text';
const KEY = 'AB'.repeat(32);
const IV = 'cd'.repeat(16);

/** One folder with a clear file, a password and an openssl of our own. */
function prepare(host) {
	const real = findProgram('openssl');
	assert.ok(real, 'openssl is required by this check');
	const flag = (name) => path.join(host.root, name);
	const set = (name) => `[ -e ${quote(flag(name))} ]`;
	host.double(
		'openssl',
		`if [ "$1" = dgst ]; then
	if ${set('digests-allowed')}; then
		left=$(cat ${quote(flag('digests-allowed'))})
		[ "$left" -gt 0 ] || exit 1
		echo $((left - 1)) > ${quote(flag('digests-allowed'))}
	fi
	exec ${quote(real)} "$@"
fi
decrypt=
while [ "$#" -gt 0 ]; do
	case "$1" in -d) decrypt=1 ;; -in) shift; in=$1 ;; -out) shift; out=$1 ;; esac
	shift
done
if [ -n "$decrypt" ]; then
	{ if [ -n "\${in:-}" ]; then cat "$in"; else cat; fi; } | tail -c +17 | head -c ${TEXT.length} > "$out"
else
	{ printf 'Salted__12345678'; cat "$in"; printf 'padding to a block' | head -c ${32 - TEXT.length}; } > "$out"
fi
! ${set('output-appears')} || printf theirs > "$(cat ${quote(flag('output-appears'))})"
if ${set('waits')}; then : > ${quote(flag('is-waiting'))}; exec /bin/sleep 60; fi
! ${set('enc-fails')} || exit 1
if [ -s ${quote(flag('no-key'))} ]; then cat ${quote(flag('no-key'))}; exit; fi
${set('no-key')} || printf 'salt=00\\nkey=${KEY}\\niv =${IV}\\n'`
	);
	// The two commands whose macOS version is stricter, or writes otherwise.
	host.double(
		'head',
		'case "$2" in -*) echo "head: illegal byte count -- $2" >&2; exit 1 ;; esac\nexec /usr/bin/head "$@"'
	);
	host.double(
		'wc',
		`if ${set('sizes-allowed')}; then
	left=$(cat ${quote(flag('sizes-allowed'))})
	[ "$left" -gt 0 ] || exit 1
	echo $((left - 1)) > ${quote(flag('sizes-allowed'))}
fi
printf '%8s\\n' "$(/usr/bin/wc "$@")"`
	);
	const work = host.folder('work');
	const clear = host.write('work/note.txt', TEXT);
	const password = host.write('password', 'secret');
	const sealed = path.join(work, 'note.enc');
	const opened = path.join(work, 'opened.txt');
	const convert = (...args) => host.run('/bin/sh', [HELPER, ...args]);
	return {
		flag,
		work,
		clear,
		password,
		sealed,
		opened,
		convert,
		encrypt: () => convert('encrypt', clear, sealed, password),
		decrypt: (output = opened) => convert('decrypt', sealed, output, password),
		/** Whether the cipher was started. */
		ciphered: () => host.calls('openssl').some(([command]) => command === 'enc')
	};
}

/** Requires a refusal: its status, its sentence, nothing on stdout, the folder as it was. */
function refuses(mac, attempt, status, sentence) {
	const before = fs.readdirSync(mac.work).sort();
	const run = attempt();
	assert.equal(run.status, status, run.stderr);
	assert.equal(run.stdout, '');
	assert.equal(run.stderr.split('\n').at(-2), sentence);
	assert.deepEqual(fs.readdirSync(mac.work).sort(), before, 'nothing appears nor disappears');
}

const said = (sentence) => `encryptor_convert.sh: ${sentence}`;

/** Starts a conversion, signals it once a step of it waits, and tells how it ended. */
async function stopped(host, mac, signal, words, extra = {}) {
	fs.rmSync(mac.flag('is-waiting'), { force: true });
	const child = spawn('/bin/sh', [HELPER, ...words, mac.password], {
		detached: true,
		env: { PATH: `${host.bin}:/usr/bin:/bin`, HOME: host.home, ...extra },
		stdio: 'ignore'
	});
	const ended = new Promise((resolve) => {
		child.on('exit', (code, by) => resolve(by || code));
	});
	const watch = setInterval(() => {
		if (!fs.existsSync(mac.flag('is-waiting'))) return;
		clearInterval(watch);
		process.kill(-child.pid, signal);
	}, 20);
	return ended.finally(() => clearInterval(watch));
}

runScenarios('Encryptor refusal', [
	[
		'the stand-in seals and opens a file, so what follows refuses for its own reason',
		(host) => {
			const mac = prepare(host);
			for (const run of [mac.encrypt(), mac.decrypt()])
				assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
			assert.equal(fs.readFileSync(mac.opened, 'utf8'), TEXT);
			assert.deepEqual(fs.readdirSync(mac.work).sort(), ['note.enc', 'note.txt', 'opened.txt']);
		}
	],
	[
		'a wrong call is explained before anything is read',
		(host) => {
			const mac = prepare(host);
			const usage = 'usage: encryptor_convert.sh encrypt|decrypt INPUT OUTPUT PASSWORD_FILE';
			refuses(mac, () => mac.convert(), 64, usage);
			refuses(mac, () => mac.convert('encrypt', mac.clear, mac.sealed), 64, usage);
			refuses(
				mac,
				() => mac.convert('encrypt', mac.clear, mac.sealed, mac.password, 'more'),
				64,
				usage
			);
			refuses(
				mac,
				() => mac.convert('rot13', mac.clear, mac.sealed, mac.password),
				64,
				said("unknown mode 'rot13'")
			);
			refuses(
				mac,
				() => mac.convert('encrypt', mac.clear, mac.sealed, '/nowhere'),
				66,
				said('password file not found')
			);
			assert.deepEqual(host.calls('openssl'), []);
		}
	],
	[
		'an input or a destination that cannot serve is refused before the cipher',
		(host) => {
			const mac = prepare(host);
			const absent = mac.convert('encrypt', '/nowhere/file', mac.sealed, mac.password);
			assert.equal(absent.status, 1);
			assert.deepEqual(fs.readdirSync(mac.work), ['note.txt']);
			const folder = host.folder('work/folder');
			refuses(
				mac,
				() => mac.convert('encrypt', mac.clear, folder, mac.password),
				73,
				said('the output is a folder')
			);
			refuses(
				mac,
				() => mac.convert('encrypt', mac.clear, '/nowhere/out', mac.password),
				73,
				said('cannot create a stage next to the output')
			);
			fs.writeFileSync(mac.sealed, 'a plain text file');
			refuses(mac, mac.decrypt, 1, said('not an Encryptor file'));
			assert.equal(mac.ciphered(), false);
		}
	],
	[
		'a second stage that cannot be created takes the first one away',
		(host) => {
			const mac = prepare(host);
			host.double(
				'mktemp',
				`[ ! -e ${quote(mac.flag('one'))} ] || exit 1\n: > ${quote(mac.flag('one'))}\nexec /usr/bin/mktemp "$@"`
			);
			refuses(mac, mac.encrypt, 73, said('cannot create a stage next to the output'));
			assert.equal(host.calls('mktemp').length, 2);
			assert.equal(mac.ciphered(), false);
		}
	],
	[
		'an OpenSSL that fails or prints no key gives no file, in either direction',
		(host) => {
			const mac = prepare(host);
			host.write('enc-fails', '');
			refuses(mac, mac.encrypt, 1, said('OpenSSL could not encrypt'));
			fs.renameSync(mac.flag('enc-fails'), mac.flag('no-key'));
			refuses(mac, mac.encrypt, 1, said('OpenSSL printed no key'));
			for (const half of [`key=${KEY}\niv =12\n`, `key=12\niv =${IV}\n`]) {
				host.write('no-key', half);
				refuses(mac, mac.encrypt, 1, said('OpenSSL printed no key'));
			}
			fs.renameSync(mac.flag('no-key'), mac.flag('spare'));
			assert.equal(mac.encrypt().status, 0);
			host.write('enc-fails', '');
			refuses(mac, mac.decrypt, 1, said('wrong password or corrupted file'));
			fs.renameSync(mac.flag('enc-fails'), mac.flag('no-key'));
			refuses(mac, mac.decrypt, 1, said('OpenSSL printed no key'));
		}
	],
	[
		'a container whose tag cannot be computed or does not verify is never published',
		(host) => {
			const mac = prepare(host);
			// Six digests: the tag key, the tag, then the check, two each.
			host.write('digests-allowed', '2');
			refuses(mac, mac.encrypt, 1, said('the tag could not be computed'));
			host.write('digests-allowed', '4');
			refuses(mac, mac.encrypt, 1, said('the container does not verify'));
			host.write('digests-allowed', '6');
			host.write('sizes-allowed', '1');
			const unread = mac.encrypt();
			assert.deepEqual(
				[unread.status, unread.stderr],
				[1, `${said('the container does not verify')}\n`]
			);
			host.write('digests-allowed', '6');
			host.write('sizes-allowed', '2');
			assert.equal(mac.encrypt().status, 0);
		}
	],
	[
		'a container cut short is refused by its length, before the password is tried',
		(host) => {
			const mac = prepare(host);
			assert.equal(mac.encrypt().status, 0);
			const whole = fs.readFileSync(mac.sealed);
			assert.deepEqual(whole.subarray(0, 16), HEADER);
			host.forget();
			for (const kept of [16, 40, 79, whole.length - 1, whole.length - 16 - 16]) {
				fs.writeFileSync(mac.sealed, whole.subarray(0, kept));
				refuses(mac, mac.decrypt, 1, said('the file is truncated'));
			}
			assert.equal(mac.ciphered(), false);
			// One block is the shortest message; its tag, not its length, refuses it.
			fs.writeFileSync(mac.sealed, whole.subarray(0, 16 + 16 + 16 + TAG_BYTES));
			refuses(mac, mac.decrypt, 1, said('wrong password or corrupted file'));
			assert.equal(mac.ciphered(), true);
		}
	],
	[
		'one changed byte anywhere refuses the file and keeps the approved destination',
		(host) => {
			const mac = prepare(host);
			assert.equal(mac.encrypt().status, 0);
			const whole = fs.readFileSync(mac.sealed);
			fs.writeFileSync(mac.opened, 'former');
			for (const at of [20, 40, whole.length - 1]) {
				const changed = Buffer.from(whole);
				changed[at] ^= 1;
				fs.writeFileSync(mac.sealed, changed);
				refuses(mac, mac.decrypt, 1, said('wrong password or corrupted file'));
				assert.equal(fs.readFileSync(mac.opened, 'utf8'), 'former');
			}
			const key = Buffer.from(KEY + IV, 'hex');
			const info = Buffer.from('ergopti-encryptor-v2-mac\u0001', 'latin1');
			const macKey = crypto.createHmac('sha256', key).update(info).digest();
			const tag = crypto
				.createHmac('sha256', macKey)
				.update(whole.subarray(0, -TAG_BYTES))
				.digest();
			assert.deepEqual(whole.subarray(-TAG_BYTES), tag, 'the tag is the one of the format');
		}
	],
	[
		'a former container never replaces a file, not even one that appears meanwhile',
		(host) => {
			const mac = prepare(host);
			fs.writeFileSync(mac.sealed, `Salted__12345678${TEXT}..`);
			const kept = said('a former-container file never replaces an existing file');
			fs.writeFileSync(mac.opened, 'former');
			refuses(mac, mac.decrypt, 65, kept);
			assert.equal(mac.ciphered(), false);
			const late = path.join(mac.work, 'late.txt');
			host.write('output-appears', late);
			const run = mac.decrypt(late);
			assert.equal(run.status, 65);
			assert.equal(run.stderr, `${kept}\n`);
			assert.equal(fs.readFileSync(late, 'utf8'), 'theirs');
			assert.deepEqual(fs.readdirSync(mac.work).sort(), [
				'late.txt',
				'note.enc',
				'note.txt',
				'opened.txt'
			]);
			// A current container was approved: it replaces what appeared.
			assert.equal(mac.encrypt().status, 0);
			assert.equal(mac.decrypt(late).status, 0);
			assert.equal(fs.readFileSync(late, 'utf8'), TEXT);
		}
	],
	[
		'a former container with a wrong password is refused, and a good one opens',
		(host) => {
			const mac = prepare(host);
			fs.writeFileSync(mac.sealed, `Salted__12345678${TEXT}..`);
			host.write('enc-fails', '');
			refuses(mac, mac.decrypt, 1, said('wrong password or corrupted file'));
			fs.renameSync(mac.flag('enc-fails'), mac.flag('spare'));
			assert.equal(mac.decrypt().status, 0);
			assert.equal(fs.readFileSync(mac.opened, 'utf8'), TEXT);
		}
	],
	[
		'a result that cannot be given its mode or its name is taken back',
		(host) => {
			const mac = prepare(host);
			for (const step of ['chmod', 'mv']) {
				const double = host.double(step, 'exit 1');
				refuses(mac, mac.encrypt, 74, said('cannot publish the converted file'));
				fs.renameSync(double, mac.flag(`${step}-away`));
			}
			host.double('mv', 'exec /bin/mv "$@"');
			assert.equal(mac.encrypt().status, 0);
			assert.equal(host.calls('mv').at(-1)[0], '-f');
		}
	],
	[
		'the result has the mode the user gives new files',
		(host) => {
			const mac = prepare(host);
			for (const [mask, mode] of [
				['022', 0o644],
				['077', 0o600],
				['002', 0o664]
			]) {
				const run = host.run('/bin/sh', [
					'-c',
					'umask "$1"; shift; exec /bin/sh "$@"',
					'masked',
					mask,
					HELPER,
					'encrypt',
					mac.clear,
					mac.sealed,
					mac.password
				]);
				assert.equal(run.status, 0, run.stderr);
				assert.equal(fs.statSync(mac.sealed).mode & 0o777, mode);
			}
		}
	],
	[
		'(encryptor-stopped-leaves-stage) a conversion that is stopped leaves no hidden clear text',
		async (host) => {
			const mac = prepare(host);
			assert.equal(mac.encrypt().status, 0);
			host.write('waits', '');
			for (const [mode, input, output] of [
				['decrypt', mac.sealed, mac.opened],
				['encrypt', mac.clear, path.join(mac.work, 'second.enc')]
			])
				for (const [signal, status] of [
					['SIGTERM', 143],
					['SIGHUP', 129],
					['SIGINT', 130]
				]) {
					assert.equal(await stopped(host, mac, signal, [mode, input, output]), status);
					assert.deepEqual(fs.readdirSync(mac.work).sort(), ['note.enc', 'note.txt'], signal);
				}
		}
	],
	[
		'stopped before it made anything, a conversion removes nothing the environment names',
		async (host) => {
			const mac = prepare(host);
			const theirs = host.write('theirs', 'theirs');
			host.double('mktemp', `: > ${quote(mac.flag('is-waiting'))}\nexec /bin/sleep 60`);
			const words = ['encrypt', mac.clear, mac.sealed];
			const named = { stage: theirs, envelope: theirs };
			assert.equal(await stopped(host, mac, 'SIGTERM', words, named), 143);
			assert.equal(fs.readFileSync(theirs, 'utf8'), 'theirs');
		}
	]
]);
