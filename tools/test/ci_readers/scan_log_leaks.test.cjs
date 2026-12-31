// tools/test/ci_readers/scan_log_leaks.test.cjs

/**
 * ==============================================================================
 * MODULE: Leak Scanner Tests
 * DESCRIPTION:
 * scan-log-leaks.cjs counts what the raw logs of a machine hold and what is left of it once
 * they are redacted. It prints counts, never a line of log.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const AppDirs = require('../lib/app-dirs.cjs');

const SCANNER = path.join(__dirname, '..', 'scan-log-leaks.cjs');
const HOME = path.join(path.sep, 'home', 'ada.l');
const UNIX_HOME = ['', 'home', 'ada.l'].join('/');
const OTHER_HOME = ['', 'home', 'bob'].join('/');
/** Loaded before the scanner: another user, another system, or a redactor that does nothing. */
const HOST = `
const os = require('node:os');
const { user, home, platform, blind, absent } = JSON.parse(process.env.PLANTED_HOST);
os.userInfo = () => ({ username: user });
os.homedir = () => home;
if (platform) Object.defineProperty(process, 'platform', { value: platform });
const fs = require('node:fs');
const read = fs.readFileSync;
if (blind || absent) fs.readFileSync = (file, ...rest) =>
	/redact\\.js$/.test(String(file)) ? (blind ? 'window.ErgoptiRedact = { apply: (line) => line };' : 'window.other = 1;') : read(file, ...rest);
`;

/** Scans a folder of logs as one user of one machine. */
function scan(t, logs, { args = (folder) => [folder], env = {}, ...host } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-leaks-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const folder = path.join(root, 'logs');
	fs.mkdirSync(folder);
	for (const [name, text] of Object.entries(logs)) fs.writeFileSync(path.join(folder, name), text);
	const plant = path.join(root, 'host.cjs');
	fs.writeFileSync(plant, HOST);
	const run = spawnSync(process.execPath, ['--require', plant, SCANNER, ...args(folder, root)], {
		encoding: 'utf8',
		env: {
			...process.env,
			...env,
			PLANTED_HOST: JSON.stringify({ user: 'ada.l', home: HOME, ...host })
		}
	});
	const counts = Object.fromEntries(
		[...run.stdout.matchAll(/^(\w+) +raw +(\d+) {2}after (\d+)$/gm)].map(([, name, raw, after]) => [
			name,
			[Number(raw), Number(after)]
		])
	);
	return { ...run, counts, root };
}
const CLASSES = [
	'email',
	'url_credential',
	'token_prefix',
	'bearer',
	'other_profile',
	'ip_address',
	'home_folder',
	'account_name'
];
/** The classes one line belongs to, read by a redactor that changes nothing. */
const classesOf = (t, lines, host = {}) =>
	Object.entries(scan(t, { 'a.log': lines.join('\n') }, { blind: true, ...host }).counts)
		.filter(([, [raw]]) => raw > 0)
		.map(([name, [raw]]) => `${name} ${raw}`);

test('clean logs: every class is counted, and none is left', (t) => {
	const { status, stdout, stderr } = scan(t, {
		'a.log': 'one\ntwo',
		'b.log': 'three\r\nfour\r\n',
		'notes.txt': 'ada@example.org'
	});
	assert.deepEqual([status, stderr], [0, '']);
	assert.equal(
		stdout,
		`lines scanned: 5\n${CLASSES.map((name) => `${name.padEnd(16)} raw       0  after 0\n`).join('')}[OK] no scanned leak class survives redaction.\n`
	);
});

test('what the redactor hides is counted before, and gone after', (t) => {
	const { status, stdout, counts } = scan(t, {
		'a.log': `mail ada@example.org\nmail bob@example.org\nin ${HOME}/x\n`
	});
	assert.equal(status, 0, stdout);
	assert.deepEqual(
		[counts.email, counts.home_folder],
		[
			[2, 0],
			[1, 0]
		]
	);
	assert.ok(!stdout.includes('example.org') && !stdout.includes('ada'));
});

test('a leak that survives is named, and never shown', (t) => {
	const { status, stdout, stderr, counts } = scan(
		t,
		{ 'a.log': 'mail ada@example.org\nat 10.0.0.1\n' },
		{ blind: true }
	);
	assert.equal(status, 1);
	assert.deepEqual(
		[counts.email, counts.ip_address],
		[
			[1, 1],
			[1, 1]
		]
	);
	assert.equal(stderr, '[FAIL] classes still present after redaction: email, ip_address\n');
	assert.ok(!stdout.includes('[OK]') && !stdout.includes('example'));
});

test('each class is seen where it is, and only there', (t) => {
	const key = 'A1b2C3d4E5f6G7h8';
	for (const [expected, ...lines] of [
		['email', 'a.b+c@d-e.f.org', 'x@y.co'],
		['url_credential', 'https://a:b@host/x'],
		[
			'token_prefix',
			...['sk-', 'ghp_', 'gho_', 'ghu_', 'ghs_', 'ghr_', 'github_pat_', 'hf_', 'AIza'].map(
				(prefix) => `key ${prefix}${key}`
			)
		],
		['bearer', 'Bearer abcdefgh', 'bearer \tab.c_d~e+/='],
		['other_profile', `${OTHER_HOME}/x`, '/Users/bob', 'C:\\Users\\bob\\x', '/HOME/bob'],
		['ip_address', 'at 192.168.1.10:80', '1.2.3.4']
	])
		assert.deepEqual(classesOf(t, lines), [`${expected} ${lines.length}`], expected);
	assert.deepEqual(
		classesOf(t, [
			'a@b',
			'a@b.c',
			'http://host/a@',
			`sk-${key.slice(1)}`,
			`xsk-${key}`,
			'bearer abcdefg',
			'bearerabcdefgh',
			'/home/<user>/x',
			['', 'Users', 'Public', 'x'].join('/'),
			'/Users/Shared',
			'\\Users\\Default\\x',
			'/homes/bob',
			'1.2.3',
			'1.2.3.4567',
			'v1234.1.1.1',
			'nothing'
		]),
		[]
	);
});

test('the account and its home are those of the user of this machine', (t) => {
	const host = { user: 'a.b', home: '/srv/a+b' };
	assert.deepEqual(classesOf(t, ['by a.b today', 'in /srv/a+b/x'], host), [
		'home_folder 1',
		'account_name 1'
	]);
	assert.deepEqual(
		classesOf(
			t,
			['by axb today', 'by xa.b today', 'by a.bx today', 'in /srv/aab', 'BY A.B', '/SRV/A+B'],
			host
		),
		[]
	);
	assert.deepEqual(classesOf(t, ['BY A.B', 'IN /SRV/A+B/X'], { ...host, platform: 'win32' }), [
		'home_folder 1',
		'account_name 1'
	]);
	assert.deepEqual(classesOf(t, ['by ab today'], { ...host, user: 'ab' }), []);
	assert.deepEqual(classesOf(t, ['by abc today'], { ...host, user: 'abc' }), ['account_name 1']);
});

test('a configuration folder is a class of its own, however it is written', (t) => {
	const config = `${UNIX_HOME}/my+conf`;
	const args = (given) => (folder) => [folder, given];
	const lines = [
		`${config}/x`,
		'~/my+conf/x',
		'\\home\\ada.l\\my+conf',
		'~\\my+conf',
		'~/mycconf',
		'/MY+CONF'
	];
	const seen = scan(
		t,
		{ 'a.log': lines.join('\n') },
		{ blind: true, args: args(`${config}/`), home: UNIX_HOME }
	);
	assert.deepEqual(seen.counts.config_dir, [4, 4]);
	assert.match(seen.stdout, /^config_dir {7}raw {7}4 {2}after 4$/m);
	assert.deepEqual(
		scan(t, { 'a.log': lines.join('\n') }, { args: args(`${config}\\/`), home: UNIX_HOME }).counts
			.config_dir,
		[4, 0]
	);
	const folded = scan(
		t,
		{ 'a.log': '~/MY+CONF/x' },
		{ blind: true, args: args(config), home: UNIX_HOME, platform: 'win32' }
	);
	assert.deepEqual(folded.counts.config_dir, [1, 1]);
	assert.deepEqual(
		scan(t, { 'a.log': '~/MY+CONF/x' }, { args: args(config), home: UNIX_HOME, platform: 'win32' })
			.counts.config_dir,
		[1, 0]
	);
	assert.equal('config_dir' in scan(t, { 'a.log': 'x' }, { args: args('') }).counts, false);
	const outside = scan(t, { 'a.log': '/opt/conf/x' }, { blind: true, args: args('/opt/conf') });
	assert.deepEqual(outside.counts.config_dir, [1, 1]);
});

test('a folder of the same name elsewhere is no configuration folder', (t) => {
	const options = {
		blind: true,
		home: UNIX_HOME,
		args: (folder) => [folder, `${UNIX_HOME}/my+conf`]
	};
	const count = (line, more = {}) =>
		scan(t, { 'a.log': line }, { ...options, ...more }).counts.config_dir;
	assert.deepEqual(count('in /my+conf/x'), [0, 0]);
	assert.deepEqual(count('in ~/MY+CONF/x', { platform: 'linux' }), [0, 0]);
	assert.deepEqual(count('in ~/MY+CONF/x', { platform: 'win32' }), [1, 1]);
});

test('one leak that survives is a failure', (t) => {
	const { status, stderr } = scan(t, { 'a.log': 'at 10.0.0.1' }, { blind: true });
	assert.deepEqual(
		[status, stderr],
		[1, '[FAIL] classes still present after redaction: ip_address\n']
	);
});

test('without a folder, the logs of the running system are scanned', (t) => {
	const none = () => [];
	for (const [platform, name] of [
		['linux', 'linux'],
		['darwin', 'macos'],
		['win32', 'windows']
	]) {
		const table = AppDirs.data.logs[name];
		const below = AppDirs.segments(`logs.${name}`, name);
		const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-default-logs-'));
		t.after(() => fs.rmSync(root, { recursive: true, force: true }));
		const plant = (...base) => {
			const folder = path.join(root, ...base, ...below);
			fs.mkdirSync(folder, { recursive: true });
			fs.writeFileSync(path.join(folder, 'a.log'), 'one line of log\nand two');
		};
		const run = (env) => scan(t, {}, { args: none, platform, home: root, env });
		if (table.base === 'HOME') {
			plant();
			assert.match(run({}).stdout, /^lines scanned: 2$/m, name);
			continue;
		}
		plant('named');
		assert.match(
			run({ [table.base]: path.join(root, 'named') }).stdout,
			/^lines scanned: 2$/m,
			name
		);
		if (table.base_fallback) {
			plant(...table.base_fallback);
			assert.match(run({ [table.base]: '' }).stdout, /^lines scanned: 2$/m, name);
		} else {
			const refused = run({ [table.base]: '' });
			assert.equal(refused.status, 1);
			assert.ok(
				refused.stderr.includes(`${table.base} is not set: no default log folder on this machine`),
				refused.stderr
			);
		}
	}
});

test('a folder or a redactor that is absent is refused', (t) => {
	const absent = scan(t, {}, { args: (folder) => [path.join(folder, 'none')] });
	assert.deepEqual(
		[absent.status, absent.stdout, absent.stderr],
		[1, '', '[FAIL] log folder not found: none\n']
	);
	const { status, stderr } = scan(t, { 'a.log': 'x' }, { absent: true });
	assert.equal(status, 1);
	assert.match(stderr, /redact\.js did not define window\.ErgoptiRedact/);
});
