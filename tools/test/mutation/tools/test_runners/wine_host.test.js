// tools/test/mutation/tools/test_runners/wine_host.test.js

/**
 * ==============================================================================
 * MODULE: The Wine Host
 * DESCRIPTION:
 * When a host can run the Windows suite and what to install when it cannot, how
 * the cached prefix is made once, and what a session opens, gives and cleans.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const SCRIPT = tool('test', 'lib', 'wine-host.cjs');
const INSTALL = 'install it with: sudo bash tools/dev/install-cloud-host.sh';
const EXTRA =
	'\nmodule.exports = { ...module.exports, install, fetchPinned, startDisplay, prefixContents, sha256, onPath, must };';
const VERSION = 'wine-9.0 (Ubuntu)';
const digest = (text) => createHash('sha256').update(text).digest('hex');
const PINS = {
	runtime: { asset: 'ahk.zip', version: '2.0', url: 'https://x/ahk.zip', sha256: digest('ahk') },
	curl: { asset: 'curl.zip', version: '8.1', url: 'https://x/curl.zip', sha256: digest('curl') },
	node: { asset: 'node.exe', version: '22.1', url: 'https://x/node.exe', sha256: digest('node') }
};

/**
 * A host with a cache folder and commands that do what the test says.
 * @param {Record<string, function(string[], object): object|void>} commands Answers by
 *   program name; the default ones do what the real programs do to the disk.
 */
function host(t, { commands = {}, env = {}, platform = 'linux', argv = [], main = false } = {}) {
	const root = temporary(t);
	const bin = path.join(root, 'bin');
	fs.mkdirSync(bin);
	for (const name of ['wineserver', 'Xvfb', 'unzip']) fs.writeFileSync(path.join(bin, name), '');
	const cache = path.join(root, 'cache');
	const pinned = (name, value) => {
		fs.writeFileSync(path.join(root, name), JSON.stringify(value));
		return path.join(root, name);
	};
	const pins = {
		'windows_release_toolchain.json': pinned('toolchain.json', { runtime: PINS.runtime }),
		'cloud-host-pins.json': pinned('pins.json', {
			windows_curl: PINS.curl,
			windows_node: PINS.node
		})
	};
	const calls = [];
	const killed = [];
	const displays = [];
	const completed = [];
	const defaults = {
		wine: (args) =>
			args[0] === '--version'
				? { stdout: `${VERSION}\n` }
				: args[0] === 'cmd'
					? { stdout: 'C:\\users\\RUNNER~1\\Temp\r\n' }
					: {},
		curl: (args) =>
			fs.writeFileSync(
				args.at(-2),
				Object.entries(PINS)
					.find(([, pin]) => pin.url === args.at(-1))[1]
					.asset.split('.')[0]
			),
		wineboot: (_, options) =>
			fs.mkdirSync(path.join(options.env.WINEPREFIX, 'drive_c', 'windows', 'system32'), {
				recursive: true
			}),
		cp: (args) =>
			fs.cpSync(args[1], path.join(args[2], path.basename(args[1])), { recursive: true })
	};
	const spawnSync = (command, args, options) => {
		const name = path.basename(command);
		calls.push({ name, command, args, options });
		const answer = (commands[name] ?? defaults[name])?.(args, options) || {};
		return { status: 0, stdout: '', stderr: '', ...answer };
	};
	const spawn = (command, args, options) => {
		const child = new EventEmitter();
		child.kill = () => killed.push(displays.indexOf(child));
		displays.push(child);
		calls.push({ name: command, args, options });
		if (commands.Xvfb) commands.Xvfb(options.stdio[3]);
		else fs.writeSync(options.stdio[3], `${displays.length + 40}\n`);
		return child;
	};
	const process_ = fakeProcess({
		platform,
		pid: process.pid,
		argv: ['node', SCRIPT, ...argv],
		env: { PATH: bin, ERGOPTI_WINE_CACHE: cache, ...env }
	});
	const console_ = fakeConsole();
	const { exports } = load(SCRIPT, {
		main,
		extra: EXTRA,
		process: process_,
		console: console_,
		fakes: {
			fs,
			child_process: { spawn, spawnSync },
			'../../lib/repo-paths.cjs': {
				rel: repoPaths.rel,
				abs: (...parts) => pins[parts.at(-1)] ?? assert.fail(`unexpected ${parts}`)
			},
			'./wine-kernel32.cjs': {
				FORWARDS: { One: 'k.One', Two: 'k.Two' },
				OVERRIDE: 'kernel32=n',
				completeKernel32: (file) => completed.push(file)
			}
		}
	});
	const of = (name) => calls.filter((call) => call.name === name);
	return {
		wine: exports,
		root,
		bin,
		cache,
		calls,
		of,
		killed,
		displays,
		completed,
		process: process_,
		console: console_
	};
}

/** A host whose cache is ready. */
function readyHost(t, options) {
	const world = host(t, options);
	const prefix = path.join(world.cache, 'prefix');
	fs.mkdirSync(path.join(prefix, 'drive_c', 'windows'), { recursive: true });
	fs.mkdirSync(path.join(prefix, 'drive_c', 'users'));
	fs.writeFileSync(path.join(prefix, 'drive_c', 'windows', 'system'), 'big');
	fs.writeFileSync(path.join(prefix, 'system.reg'), 'reg');
	fs.writeFileSync(path.join(world.cache, 'ahk.zip'), 'ahk');
	fs.writeFileSync(path.join(prefix, 'prefix-contents'), `${world.wine.prefixContents(VERSION)}\n`);
	return { ...world, prefix };
}

test('a host with everything can run the suite', (t) => {
	const { wine, process: process_ } = readyHost(t);
	assert.equal(wine.unavailable(), null);
	assert.equal(process_.exitCode, undefined);
});

test('each thing a host lacks is named with the command that installs it', (t) => {
	const lacks = (change, options) => {
		const world = readyHost(t, options);
		change(world);
		return world.wine.unavailable();
	};
	const nothing = () => {};
	assert.equal(
		lacks(nothing, { platform: 'darwin' }),
		'Wine runs the AutoHotkey suite on Linux hosts only'
	);
	for (const wine of [() => ({ error: new Error('x') }), () => ({ status: 1 })])
		assert.equal(lacks(nothing, { commands: { wine } }), `Wine is not installed; ${INSTALL}`);
	for (const name of ['Xvfb', 'unzip'])
		assert.equal(
			lacks(({ bin }) => fs.rmSync(path.join(bin, name))),
			`${name} is not installed; ${INSTALL}`
		);
	for (const change of [
		({ cache }) => fs.rmSync(path.join(cache, 'ahk.zip')),
		({ cache }) => fs.writeFileSync(path.join(cache, 'ahk.zip'), 'cut')
	])
		assert.match(
			lacks(change),
			/^the pinned AutoHotkey 2\.0 archive is not in .*cache; install it/
		);
	for (const change of [
		({ prefix }) => fs.rmSync(path.join(prefix, 'prefix-contents')),
		({ prefix }) => fs.writeFileSync(path.join(prefix, 'prefix-contents'), 'another')
	])
		assert.match(
			lacks(change),
			/cache holds no prefix of wine-9\.0 \(Ubuntu\) curl 8\.1 node 22\.1 kernel32 k\.One k\.Two registry Managed UBR; install it/
		);
});

test('the cache follows the variables of the user', (t) => {
	const at = (env) => {
		const { wine } = host(t, { env });
		return /archive is not in (.*); install/.exec(wine.unavailable())[1];
	};
	assert.equal(at({ ERGOPTI_WINE_CACHE: '/mine' }), '/mine');
	assert.equal(at({ ERGOPTI_WINE_CACHE: '', XDG_CACHE_HOME: '/xdg' }), '/xdg/ergopti-wine');
	assert.match(at({ ERGOPTI_WINE_CACHE: '', XDG_CACHE_HOME: '' }), /^\/.+\/\.cache\/ergopti-wine$/);
});

test('a program is looked for in each folder of PATH', (t) => {
	const { wine, bin, process: process_ } = host(t);
	assert.equal(wine.onPath('Xvfb'), path.join(bin, 'Xvfb'));
	process_.env.PATH = `/absent:${bin}`;
	assert.equal(wine.onPath('unzip'), path.join(bin, 'unzip'));
	delete process_.env.PATH;
	assert.equal(wine.onPath('unzip'), null);
});

test('a first install fetches, checks and prepares; a second one does nothing', (t) => {
	const {
		wine,
		cache,
		of,
		killed,
		completed,
		console: said
	} = host(t, { env: { TMPDIR: '/t', HOME: '/h', https_proxy: 'p' } });
	wine.install();
	assert.deepEqual(
		of('curl').map(({ args }) => args),
		['ahk.zip', 'curl.zip', 'node.exe'].map((name) => [
			'-fsSL',
			'--retry',
			'4',
			'-o',
			path.join(cache, `${name}.part`),
			`https://x/${name}`
		])
	);
	const prefix = path.join(cache, 'prefix');
	const system = path.join(prefix, 'drive_c', 'windows', 'system32');
	const [boot] = of('wineboot');
	assert.deepEqual([boot.args, boot.options.timeout], [['--init'], 180000]);
	assert.deepEqual(boot.options.env, {
		PATH: boot.options.env.PATH,
		ERGOPTI_WINE_CACHE: cache,
		HOME: '/h',
		WINEPREFIX: prefix,
		WINEDEBUG: '-all',
		WINEDLLOVERRIDES: 'mscoree=;mshtml=;winemenubuilder.exe=;kernel32=n',
		DISPLAY: ':41',
		LC_ALL: 'C.UTF-8'
	});
	const added = of('wine').filter(({ args }) => args[0] === 'reg');
	assert.deepEqual(
		added.map(({ args }) => args),
		[
			['reg', 'add', 'HKCU\\Software\\Wine\\X11 Driver', '/v', 'Managed', '/d', 'N', '/f'],
			[
				'reg',
				'add',
				'HKLM\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion',
				'/v',
				'UBR',
				'/t',
				'REG_DWORD',
				'/d',
				'1',
				'/f'
			]
		]
	);
	assert.ok(
		added.every(({ options }) => options.env.WINEPREFIX === prefix && options.timeout === 180000)
	);
	const [wait] = of('wineserver');
	assert.deepEqual(
		[wait.args, wait.options.env.WINEPREFIX, wait.options.timeout],
		[['--wait'], prefix, 180000]
	);
	assert.deepEqual(
		of('unzip').map(({ args }) => args),
		[['-q', '-j', path.join(cache, 'curl.zip'), '*/bin/curl.exe', '-d', system]]
	);
	assert.equal(fs.readFileSync(path.join(system, 'node.exe'), 'utf8'), 'node');
	assert.deepEqual(completed, [path.join(system, 'kernel32.dll')]);
	assert.deepEqual(killed, [0], 'its display ends');
	assert.equal(wine.unavailable(), null);
	assert.deepEqual(said.out, [`wine-host: ${VERSION} with AutoHotkey 2.0 is ready in ${cache}`]);
	wine.install();
	assert.deepEqual([of('curl').length, of('wineboot').length, said.out.length], [3, 1, 2]);
});

test('a prefix of other contents is made again from nothing', (t) => {
	const { wine, prefix } = readyHost(t);
	fs.writeFileSync(path.join(prefix, 'prefix-contents'), 'old');
	wine.install();
	assert.ok(!fs.existsSync(path.join(prefix, 'system.reg')));
	assert.equal(wine.unavailable(), null);
});

test('an install that cannot go on says why, and leaves no display', (t) => {
	assert.throws(() => host(t, { commands: { wine: () => ({ status: 1 }) } }).wine.install(), {
		message: 'Wine is not installed; run: sudo bash tools/dev/install-cloud-host.sh'
	});
	const broken = host(t, { commands: { wineboot: () => ({ status: 3, stderr: ' why \n' }) } });
	assert.throws(() => broken.wine.install(), { message: 'wineboot --init exited 3: why' });
	assert.deepEqual(broken.killed, [0]);
	assert.match(broken.wine.unavailable(), /holds no prefix of/);
});

test('a download of another content is refused and removed', (t) => {
	const { wine, cache } = host(t, {
		commands: { curl: (args) => fs.writeFileSync(args.at(-2), 'other') }
	});
	assert.throws(() => wine.install(), {
		message: 'the sha256 of https://x/ahk.zip is not the pinned one'
	});
	assert.deepEqual(fs.readdirSync(cache), []);
});

test('a command that fails is told with what it said', (t) => {
	const answers = {
		gone: { error: new Error('ENOENT') },
		killed: { status: null, signal: 'SIGKILL', stderr: null },
		bad: { status: 4, stderr: 'no\n' }
	};
	const { wine, of } = host(t, {
		commands: Object.fromEntries(
			Object.entries(answers).map(([name, answer]) => [name, () => answer])
		)
	});
	assert.throws(() => wine.must('gone', []), /^Error: ENOENT$/);
	assert.throws(() => wine.must('killed', ['a', 'b']), { message: 'killed a b exited SIGKILL: ' });
	assert.throws(() => wine.must('bad', []), { message: 'bad  exited 4: no' });
	wine.must('good', ['x'], { cwd: '/' });
	assert.deepEqual(of('good')[0].options, { encoding: 'utf8', cwd: '/' });
	assert.equal(wine.must('good', []), undefined);
});

test('a display is waited for until it says its number', (t) => {
	let descriptor;
	let looks = 0;
	const { wine, of, killed } = host(t, { commands: { Xvfb: (out) => (descriptor = out) } });
	const { readFileSync } = fs;
	t.mock.method(fs, 'readFileSync', (file, ...rest) => {
		if (String(file).endsWith('/display')) {
			looks += 1;
			if (looks === 2) fs.writeSync(descriptor, '7');
			if (looks === 3) fs.writeSync(descriptor, '2\n');
		}
		return readFileSync(file, ...rest);
	});
	const { display } = wine.startDisplay();
	assert.deepEqual([display, looks, killed], [':72', 4, []]);
	const [{ args, options }] = of('Xvfb');
	assert.deepEqual(args, [
		'-displayfd',
		'3',
		'-screen',
		'0',
		'1280x1024x24',
		'-nolisten',
		'tcp',
		'-noreset'
	]);
	assert.deepEqual(options.stdio.slice(0, 3), ['ignore', 'ignore', 'ignore']);
});

test('a display that never answers is ended', (t) => {
	const { wine, killed } = host(t, { commands: { Xvfb: () => {} } });
	let now = 0;
	t.mock.method(Date, 'now', () => (now += 30000));
	assert.throws(() => wine.startDisplay(), /Xvfb did not start/);
	assert.deepEqual(killed, [0]);
	assert.equal(now, 120000, 'a minute is given');
});

test('a session opens its desktops, each with its own copy and display', (t) => {
	const { wine, cache, of, prefix, killed, displays } = readyHost(t);
	const session = wine.openSession(2);
	const sessions = path.join(cache, 'sessions');
	assert.deepEqual(fs.readdirSync(sessions), [path.basename(session.root)]);
	assert.ok(path.basename(session.root).startsWith(`${process.pid}-`));
	assert.equal(session.ahk, path.join(session.root, 'AutoHotkey64.exe'));
	assert.deepEqual(of('unzip')[0].args, [
		'-q',
		path.join(cache, 'ahk.zip'),
		'AutoHotkey64.exe',
		'-d',
		session.root
	]);
	assert.deepEqual(
		session.desktops.map(({ index, env, temp }) => [index, env.WINEPREFIX, env.DISPLAY, temp]),
		[
			[0, path.join(session.root, 'prefix-0'), ':41', 'C:\\users\\RUNNER~1\\Temp'],
			[1, path.join(session.root, 'prefix-1'), ':42', 'C:\\users\\RUNNER~1\\Temp']
		]
	);
	const target = path.join(session.root, 'prefix-0');
	assert.deepEqual(
		of('cp')
			.slice(0, 4)
			.map(({ args }) => args),
		[
			['-a', path.join(prefix, 'prefix-contents'), target],
			['-a', path.join(prefix, 'system.reg'), target],
			['-a', path.join(prefix, 'drive_c', 'users'), path.join(target, 'drive_c')],
			['-al', path.join(prefix, 'drive_c', 'windows'), path.join(target, 'drive_c')]
		]
	);
	const profile = path.join(target, 'drive_c', 'users', 'runneradministrator', 'Temp');
	assert.ok(fs.statSync(profile).isDirectory());
	const [shorten] = of('wine').filter(({ args }) => args[0] === 'cmd');
	assert.deepEqual(shorten.args, [
		'cmd',
		'/c',
		'for %I in (C:\\users\\runneradministrator\\Temp) do @reg add HKCU\\Environment /v TEMP /d %~sI /f >nul && reg add HKCU\\Environment /v TMP /d %~sI /f >nul && echo %~sI'
	]);
	assert.deepEqual(
		[shorten.options.env, shorten.options.encoding, shorten.options.timeout],
		[session.desktops[0].env, 'utf8', 180000]
	);
	session.stop(session.desktops[1]);
	const stop = of('wineserver').at(-1);
	assert.deepEqual(
		[stop.args, stop.options],
		[['--kill'], { env: session.desktops[1].env, stdio: 'ignore' }]
	);
	const before = of('wineserver').length;
	session.dispose();
	assert.equal(of('wineserver').length, before + 2);
	assert.deepEqual([displays.length, killed], [2, [0, 1]]);
	assert.deepEqual(
		of('chmod').map(({ args }) => args),
		session.desktops.map(({ env }) => [
			'-R',
			'u+rwX',
			path.join(env.WINEPREFIX, 'drive_c', 'users')
		])
	);
	assert.deepEqual(fs.readdirSync(sessions), []);
});

test('a session clears those of dead processes only', (t) => {
	const { wine, cache } = readyHost(t);
	const sessions = path.join(cache, 'sessions');
	for (const name of ['0-dead', `${process.pid}-alive`])
		fs.mkdirSync(path.join(sessions, name), { recursive: true });
	const session = wine.openSession(0);
	assert.deepEqual(
		fs.readdirSync(sessions).sort(),
		[`${process.pid}-alive`, path.basename(session.root)].sort()
	);
});

test('a host that cannot run the suite opens no session', (t) => {
	assert.throws(() => host(t).wine.openSession(1), /the pinned AutoHotkey 2\.0 archive is not in/);
});

test('a desktop that cannot be prepared closes the whole session', (t) => {
	for (const cmd of [
		{ status: 1, stdout: 'C:\\users\\RUNNER~1\\Temp' },
		{ stdout: 'C:\\users\\runneradministrator\\Temp' },
		{ stdout: null, stderr: 'why' }
	]) {
		const wine = (args) => (args[0] === '--version' ? { stdout: VERSION } : cmd);
		const world = readyHost(t, { commands: { wine } });
		assert.throws(
			() => world.wine.openSession(1),
			/the short temporary folder was not set: (C:|why)/
		);
		assert.deepEqual(world.killed, [0]);
		assert.deepEqual(fs.readdirSync(path.join(world.cache, 'sessions')), []);
	}
});

test('what a desktop inherits is what a Windows would have', (t) => {
	const { wine } = host(t);
	const reaches = (names) => names.filter(wine.reachesWindows);
	assert.deepEqual(
		reaches(['TMPDIR', 'CI', 'GITHUB_X', 'http_proxy', 'HTTPS_PROXY', 'all_proxy', 'NO_PROXY']),
		[]
	);
	const kept = ['TMPDIR2', 'CIRCLE', 'MY_GITHUB_X', 'my_http_proxy', 'http_proxy_x', 'ftp_proxy'];
	assert.deepEqual(reaches(kept), kept);
	assert.equal(wine.windowsPath('/a/b c'), 'Z:\\a\\b c');
});

test('the command says whether the host is ready', (t) => {
	const lacking = host(t, { main: true, argv: ['--status'] });
	assert.match(lacking.console.out[0], /^wine-host: the pinned AutoHotkey 2\.0/);
	assert.equal(lacking.process.exitCode, 1);
	const { cache } = readyHost(t);
	const ready = host(t, { main: true, argv: ['--status'], env: { ERGOPTI_WINE_CACHE: cache } });
	assert.deepEqual([ready.console.out, ready.process.exitCode], [['wine-host: ready'], 0]);
	const installed = host(t, { main: true, argv: ['--install'] });
	assert.equal(installed.of('wineboot').length, 1);
	const unknown = host(t, { main: true, argv: ['--other'] });
	assert.deepEqual(
		[unknown.console.err, unknown.process.exitCode],
		[['usage: node wine-host.cjs --install | --status'], 2]
	);
	assert.equal(host(t).console.lines.length, 0, 'a module that is only read says nothing');
});
