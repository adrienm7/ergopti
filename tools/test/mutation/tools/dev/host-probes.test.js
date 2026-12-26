// tools/test/mutation/tools/dev/host-probes.test.js

/**
 * ==============================================================================
 * MODULE: Issue URL Probe and Exit-While-Opening Tests
 * DESCRIPTION:
 * The two maintainer probes with a fake network, processes, clock and file
 * system: the requests and commands they make and every line they print.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { REPO, load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

/** Lets a script's unawaited main() run to its end. */
const settle = async () => {
	for (let i = 0; i < 20; i++) await new Promise((resolve) => setImmediate(resolve));
};

/** Runs the URL probe; `answer(url)` gives {status, location}. */
async function measure(args, answer) {
	const fs = fakeFs({
		[path.join(REPO, 'up', 'data', 'defaults.json')]: JSON.stringify({
			github: { owner: 'own', repo: 'rep' }
		})
	});
	const requests = [];
	const drained = [];
	const console_ = fakeConsole();
	const exits = [];
	load(tool('dev', 'measure/measure-issue-url-limits.cjs'), {
		console: console_,
		process: fakeProcess({
			argv: ['node', 'x', ...args],
			exit: (code) => exits.push(code)
		}),
		fakes: {
			fs,
			'../../lib/repo-paths.cjs': { rel: (key) => (key === 'updater' ? 'up' : 'wrong') },
			'../../lib/product/identifiers.cjs': { hosts: { github: 'gh.test' } }
		},
		globals: {
			AbortSignal: { timeout: (ms) => `signal ${ms}` },
			fetch: async (url, options) => {
				requests.push([url, options]);
				const { status, location = null } = answer(url);
				return {
					status,
					arrayBuffer: async () => drained.push(url),
					headers: { get: (name) => (name === 'location' ? location : 'wrong') }
				};
			}
		}
	});
	await settle();
	return { requests, drained, exits, out: console_.out, err: console_.err };
}

const HEADER = 'shape    url_bytes  status  login_bytes  return_to_kept  login_status';
const BASE = 'https://gh.test/own/rep/issues/new?template=bug_report.yml&diagnostics=';

test('by default both shapes are probed at every length of the configured repository', async () => {
	const run = await measure([], () => ({ status: 200 }));
	const lengths = [3000, 4000, 5000, 6000, 6500, 7000, 7500, 8200];
	const urls = [
		...lengths.map((n) => BASE + 'a'.repeat(n - BASE.length)),
		...lengths.map((n) => BASE + '%20'.repeat(Math.ceil((n - BASE.length) / 3)))
	];
	assert.deepEqual(
		run.requests.map((r) => r[0]),
		urls
	);
	assert.deepEqual(run.requests[0][1], { redirect: 'manual', signal: 'signal 20000' });
	assert.equal(run.drained.length, 16);
	assert.equal(run.out.length, 17);
	assert.equal(run.out[0], HEADER);
	assert.equal(
		run.out[1],
		'letters        3000      200             0                -              -'
	);
	assert.match(run.out[9], /^spaces {9}\d{4} {6}200 /);
	assert.deepEqual(run.exits, []);
	assert.deepEqual(run.err, []);
});

test('a redirect is followed once and its return_to checked', async () => {
	const run = await measure(['--repo=a.b-c/d_e', '--lengths=10,200'], (url) => {
		if (url.includes('/login')) return { status: url.includes('return_to') ? 414 : 200 };
		return {
			status: 302,
			location: url.length > 150 ? '/login?return_to=x' : 'https://other.test/login'
		};
	});
	const base = BASE.replace('own/rep', 'a.b-c/d_e');
	assert.deepEqual(
		run.requests.map((r) => r[0]),
		[
			`${base}a`,
			'https://other.test/login',
			base + 'a'.repeat(200 - base.length),
			'https://gh.test/login?return_to=x',
			`${base}%20`,
			'https://other.test/login',
			base + '%20'.repeat(Math.ceil((200 - base.length) / 3)),
			'https://gh.test/login?return_to=x'
		]
	);
	assert.equal(
		run.out[1],
		`letters   ${String(base.length + 1).padStart(9)}      302            24               no            200`
	);
	assert.equal(
		run.out[2],
		'letters         200      302            18              yes            414'
	);
});

test('a malformed argument fails with its reason', async () => {
	for (const [argument, message] of [
		['--repo=a', '--repo must be owner/name, got a'],
		['--repo=a/b/c', '--repo must be owner/name, got a/b/c'],
		['--repo=a b/c', '--repo must be owner/name, got a b/c'],
		['--repo=a/b c', '--repo must be owner/name, got a/b c'],
		['--repo=/b', '--repo must be owner/name, got /b'],
		['--repo=a/', '--repo must be owner/name, got a/'],
		['--lengths=1,x', '--lengths must list positive integers'],
		['--lengths=0', '--lengths must list positive integers'],
		['--lengths=1.5', '--lengths must list positive integers'],
		['--lengths=5,-1', '--lengths must list positive integers'],
		['--other', 'unknown argument --other']
	]) {
		const run = await measure([argument], () => ({ status: 200 }));
		assert.deepEqual(run.err, [`[FAIL] issue URL probe: ${message}`], argument);
		assert.deepEqual(run.exits, [1], argument);
		assert.deepEqual(run.requests, [], argument);
	}
});

/** The probe's file system and the clock its own timers advance. */
function probeHost({ finishes, logs, events }) {
	const fs = fakeFs();
	const clock = { now: Date.parse('2026-01-02T03:04:05.000Z'), run: 0 };
	let polls = 0;
	fs.mkdtempSync = (prefix) => {
		clock.run++;
		events.push(['mkdtemp', prefix]);
		return `/tmp/scratch${clock.run}`;
	};
	fs.existsSync = (p) => {
		if (p.endsWith('done')) return finishes(clock.run, ++polls);
		return logs !== null && p === '/fixture/logs';
	};
	fs.readdirSync = () => Object.keys(logs);
	fs.readFileSync = (p, encoding) => {
		assert.equal(encoding, 'utf8');
		return logs[path.basename(p)];
	};
	fs.promises = { rm: async (p, how) => events.push(['rm', p, how]) };
	return { fs, clock };
}

/**
 * Runs the exit probe on a fake Windows. The clock advances only by the
 * script's own timers.
 */
async function exitProbe(options = {}) {
	const { platform = 'win32', env = {}, finishes = () => true, running = () => '' } = options;
	const { crash = () => '', logs = null, psError = false } = options;
	const events = [];
	const sleeps = [];
	const { fs, clock } = probeHost({ finishes, logs, events });
	const process_ = fakeProcess({ platform, env });
	const console_ = fakeConsole();
	const errors = [];
	console_.error = (error) => errors.push(error);
	load(tool('dev', 'ahk/try-ahk-exit-while-opening.cjs'), {
		console: console_,
		process: process_,
		globals: {
			Date: class extends Date {
				constructor() {
					super(clock.now);
				}
				static now() {
					return clock.now;
				}
			}
		},
		fakes: {
			fs,
			os: { tmpdir: () => '/tmp' },
			path,
			child_process: {
				spawn: (...call) => {
					events.push(['spawn', ...call]);
					return { unref: () => events.push(['unref']) };
				},
				spawnSync: (command, args, how) => {
					assert.equal(command, 'powershell');
					assert.deepEqual(args.slice(0, 3), ['-NoProfile', '-NonInteractive', '-Command']);
					assert.deepEqual(how, { encoding: 'utf8', timeout: 60000 });
					events.push(['ps', args[3]]);
					if (psError) return { error: new Error('no powershell') };
					if (args[3].startsWith('Get-WinEvent')) return { stdout: crash(clock.run) };
					return { stdout: args[3].includes('Stop-Process') ? '' : running(clock.run) };
				}
			},
			'timers/promises': {
				setTimeout: async (ms) => {
					sleeps.push(ms);
					clock.now += ms;
				}
			},
			'../../lib/product/identifiers.cjs': { app: { ahk: 'Main.ahk' } },
			'../../test/lib/ahk-startup-fixture.cjs': { STARTUP_SCRATCH_REMOVAL: 'REMOVAL' },
			'./bench-ahk-keystroke.cjs': { DEFAULT_AHK: 'C:\\ahk.exe' },
			'./bench-ahk-reload.cjs': {
				createDriver: (scratch, how) => {
					events.push(['create', scratch, how]);
					return {
						code: { windows: '/code', close: () => events.push(['close']) },
						fixture: '/fixture'
					};
				}
			},
			'./bench-ahk-startup.cjs': {
				benchmarkFixturePaths: (fixture) => ({ logDir: `${fixture}/logs` })
			}
		}
	});
	for (let i = 0; i < 40; i++) await settle();
	return { fs, events, sleeps, out: console_.out, errors, process: process_ };
}

const DELAYS = [10, 20, 30, 40, 50, 60, 70, 80, 100, 120, 250, 500, 1000];
const line = (delay, verdict) => `exit ${delay} ms after the opening: ${verdict}`;

test('only Windows can run the exit probe', async () => {
	const run = await exitProbe({ platform: 'linux' });
	assert.deepEqual(
		run.errors.map((e) => e.message),
		['Only Windows has WebView2.']
	);
	assert.equal(run.process.exitCode, 1);
	assert.deepEqual(run.events, []);
});

test('each delay boots a fresh driver, opens the window, then cleans up', async () => {
	const run = await exitProbe({ env: { KEPT: 'k' } });
	assert.deepEqual(
		run.out,
		DELAYS.map((d) => line(d, 'clean'))
	);
	assert.deepEqual(run.errors, []);
	assert.equal(run.process.exitCode, undefined);
	assert.deepEqual(
		run.sleeps,
		DELAYS.map(() => 8000)
	);
	const first = run.events.slice(0, run.events.findIndex((e) => e[0] === 'rm') + 1);
	assert.deepEqual(
		first.map((e) => e[0]),
		['mkdtemp', 'create', 'spawn', 'unref', 'ps', 'ps', 'ps', 'close', 'rm']
	);
	assert.equal(first[0][1], path.join('/tmp', 'ergopti-exit-while-opening-'));
	assert.deepEqual(first[1], ['create', '/tmp/scratch1', { wine: false }]);
	assert.deepEqual(first[2].slice(1), [
		'C:\\ahk.exe',
		['/ErrorStdOut', '/code/.ergopti_exit_while_opening.ahk'],
		{
			cwd: '/code',
			env: {
				KEPT: 'k',
				LOCALAPPDATA: '/fixture',
				ERGOPTI_EXIT_WHILE_OPENING: '/tmp/scratch1/done'
			},
			stdio: 'ignore'
		}
	]);
	const list =
		`Get-CimInstance Win32_Process -Filter "Name like 'AutoHotkey%'" | ` +
		`Where-Object { $_.CommandLine -like '*scratch1*' } | ForEach-Object { $_.ProcessId`;
	assert.equal(first[4][1], `${list} }`);
	assert.equal(
		first[5][1],
		`Get-WinEvent -FilterHashtable @{LogName='Application';ProviderName='Application Error';` +
			`StartTime=[datetime]'2026-01-02T03:04:05.000Z'} -ErrorAction SilentlyContinue | ` +
			`Where-Object { $_.Message -match 'AutoHotkey' } | ` +
			`ForEach-Object { ($_.Message -replace '\\s+', ' ').Substring(0, 200) }`
	);
	assert.equal(first[6][1], `${list}; Stop-Process -Id $_.ProcessId -Force }`);
	assert.deepEqual(first[8], ['rm', '/tmp/scratch1', 'REMOVAL']);
});

test('the script given to the driver waits for readiness and exits during the opening', async () => {
	const run = await exitProbe({ env: { ERGOPTI_AHK_EXE: 'D:\\x.exe' } });
	assert.equal(run.events.find((e) => e[0] === 'spawn')[1], 'D:\\x.exe');
	const script = run.fs.log[0];
	assert.equal(script[1], '/code/.ergopti_exit_while_opening.ahk');
	assert.equal(
		script[2],
		`\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_ExitWhileOpeningTick, 50)
#Include Main.ahk
_ExitWhileOpeningTick() {
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	SetTimer(_ExitWhileOpeningTick, 0)
	; The boot's own saves refuse an exit, and its browser warm-up has its own retirement.
	SetTimer(_ExitWhileOpeningGo, -5000)
}
_ExitWhileOpeningGo() {
	SetTimer(() => (FileAppend("exit", EnvGet("ERGOPTI_EXIT_WHILE_OPENING")), ExitApp()), -10)
	_PathsEdWeb_TryOpen()
}
`
	);
	assert.match(run.fs.log.at(-1)[2], /ExitApp\(\)\), -1000\)/);
});

test('a survivor or a recorded crash fails that delay with its evidence', async () => {
	const many = Array.from({ length: 50 }, (_, i) => `l${i}`);
	const run = await exitProbe({
		running: (n) => (n === 1 ? '42\r\n' : '\r\n'),
		crash: (n) => (n === 2 ? 'first\r\n\r\nsecond\n' : ''),
		logs: {
			'a.log': many.slice(0, 20).join('\r\n'),
			'skip.txt': 'no',
			'b.log': many.slice(20).join('\n')
		}
	});
	assert.equal(run.out[0], line(10, `the driver still runs\n${many.slice(5).join('\n')}`));
	assert.equal(run.out[1], line(20, 'first | second'));
	assert.equal(run.out[2], line(30, 'clean'));
	assert.equal(run.errors[0].message, 'The driver did not end cleanly in 2 run(s).');
	assert.equal(run.process.exitCode, 1);
});

test('a driver that never asks to end is reported after the timeout, and still cleaned', async () => {
	let polls = 0;
	const run = await exitProbe({
		finishes: (n) => {
			if (n !== 1) return true;
			polls++;
			return false;
		}
	});
	assert.equal(run.out[0], line(10, 'the driver never asked to end\nno log'));
	assert.equal(polls, 302);
	assert.equal(run.sleeps.filter((ms) => ms === 200).length, 301);
	assert.equal(run.events.filter((e) => e[0] === 'rm').length, 13);
	assert.equal(run.errors[0].message, 'The driver did not end cleanly in 1 run(s).');
});

test('a PowerShell that cannot run stops the probe', async () => {
	const run = await exitProbe({ psError: true });
	assert.equal(run.errors[0].message, 'no powershell');
	assert.deepEqual(run.out, []);
});
