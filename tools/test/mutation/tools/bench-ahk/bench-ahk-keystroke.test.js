// tools/test/mutation/tools/bench-ahk/bench-ahk-keystroke.test.js

/**
 * ==============================================================================
 * MODULE: Keystroke Benchmark Tests
 * DESCRIPTION:
 * dev/bench-ahk-keystroke.cjs with a fake interpreter and a fake private
 * code copy: the command line, the files it writes, the command and environment
 * it starts, its failures and its cleanup.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import identifiers from '../../../../lib/product/identifiers.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import usedConfig from '../../../../dev/lib/ahk-used-config.cjs';
import startup from '../../../../dev/ahk/bench-ahk-startup.cjs';

const { load, fakeProcess, until } = loader;
const SCRIPT = 'dev/ahk/bench-ahk-keystroke.cjs';
const api = load(SCRIPT).exports;
const WINDOWS = repoPaths.abs('ergoptia.windows');
const TEMPLATE = fs.readFileSync(path.join(WINDOWS, '_generated', 'config_template.toml'), 'utf8');
const BODY = fs.readFileSync(
	path.join(WINDOWS, 'tests/fixtures/core/keystroke_benchmark_body.ahk'),
	'utf8'
);
const APP = identifiers.app.ahk;

/** A temporary folder removed with its test. */
function temporary(t) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'keystroke-test-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	return folder;
}

test('the command line takes rounds from 1 to 50 and --wine', () => {
	assert.equal(api.DEFAULT_AHK, 'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe');
	assert.equal(api.POWERSHELL_CHECK, 'SetTimer(ShellRunner_CheckWinPsAtStart, -1)');
	assert.deepEqual(api.parseArgs([]), { rounds: 4, wine: false });
	assert.deepEqual(api.parseArgs(['--wine', '--rounds=1']), { rounds: 1, wine: true });
	assert.equal(api.parseArgs(['--rounds=50']).rounds, 50);
	for (const value of ['0', '51', '2.5', 'x'])
		assert.throws(() => api.parseArgs([`--rounds=${value}`]), {
			message: '--rounds must be an integer from 1 to 50.'
		});
	for (const args of [['--other'], ['--rounds'], ['--rounds=2', '--rounds=3']])
		assert.throws(() => api.parseArgs(args), { message: 'Usage: [--rounds=4] [--wine]' });
});

test('under Wine a path is seen on drive Z with backslashes', () => {
	assert.equal(api.interpreterPath('/a/b c', true), 'Z:\\a\\b c');
	assert.equal(api.interpreterPath('/a/b', false), '/a/b');
});

test('the private configuration names its folder as the interpreter sees it', (t) => {
	for (const wine of [false, true]) {
		const fixture = path.join(temporary(t), 'fixture');
		const config = path.join(fixture, 'config');
		const seen = (wine ? `Z:${config}` : config).replace(/\\/g, '/');
		assert.equal(api.writeConfiguration(fixture, wine), seen);
		assert.equal(
			fs.readFileSync(path.join(config, 'autohotkey', 'config.toml'), 'utf8'),
			usedConfig.usedConfiguration(TEMPLATE)
		);
		const { pathsFile } = startup.benchmarkFixturePaths(fixture);
		assert.equal(fs.readFileSync(pathsFile, 'utf8'), `ConfigDirPath = "${seen}"\n`);
		// Writing the same fixture again finds its folders and is no error.
		assert.equal(api.writeConfiguration(fixture, wine), seen);
	}
});

test('a start is removed only where it stands exactly once', (t) => {
	const windows = temporary(t);
	const entry = path.join(windows, APP);
	fs.writeFileSync(entry, 'a\nStart()\nb\n');
	api.removeStart(windows, 'Start()');
	assert.equal(fs.readFileSync(entry, 'utf8'), 'a\n\nb\n');
	fs.writeFileSync(path.join(windows, 'other.ahk'), 'X X');
	for (const [statement, file] of [
		['Start()', undefined],
		['X', 'other.ahk']
	])
		assert.throws(() => api.removeStart(windows, statement, file), {
			message: `« ${statement} » starts elsewhere now; this seam must follow.`
		});
	assert.equal(fs.readFileSync(path.join(windows, 'other.ahk'), 'utf8'), 'X X');
});

test('Windows starts the interpreter directly, with or without a wrapper', () => {
	assert.deepEqual(api.launchCommand({ ahk: 'ahk.exe', wrapper: 'w.ahk', wine: false }, {}), {
		command: 'ahk.exe',
		args: ['/ErrorStdOut', 'w.ahk']
	});
	assert.deepEqual(api.launchCommand({ ahk: 'built.exe', wine: false }, {}).args, ['/ErrorStdOut']);
});

test('Wine starts a batch file that sets the environment', (t) => {
	const scratch = temporary(t);
	const batch = path.join(scratch, 'run.bat');
	assert.deepEqual(
		api.launchCommand(
			{ ahk: '/opt/ahk.exe', wrapper: '/w/x.ahk', scratch, wine: true },
			{ A: '1', B: 'two' }
		),
		{ command: 'wine', args: ['cmd', '/c', `Z:${batch.replace(/\//g, '\\')}`] }
	);
	assert.equal(
		fs.readFileSync(batch, 'utf8'),
		'@echo off\r\nset A=1\r\nset B=two\r\n"Z:\\opt\\ahk.exe" /ErrorStdOut "Z:\\w\\x.ahk"\r\nexit %ERRORLEVEL%\r\n'
	);
	api.launchCommand({ ahk: 'rel.exe', scratch, wine: true }, {});
	assert.equal(
		fs.readFileSync(batch, 'utf8'),
		`@echo off\r\n"Z:${path.resolve('rel.exe').replace(/\//g, '\\')}" /ErrorStdOut\r\nexit %ERRORLEVEL%\r\n`
	);
});

/**
 * Loads the script with a fake interpreter and private copy.
 * @param {object} t The test.
 * @param {{args?: string[], platform?: string, result?: object, report?: string|null, ahkMissing?: boolean, env?: object, isMain?: boolean}} [options]
 */
function harness(
	t,
	{
		args = [],
		platform = 'win32',
		result = { status: 0 },
		report = 'row\n',
		ahkMissing = false,
		env,
		isMain = false
	} = {}
) {
	const home = temporary(t);
	const ahk = path.join(home, 'ahk.exe');
	if (!ahkMissing) fs.writeFileSync(ahk, '');
	const seen = { spawns: [], prepared: [], closed: 0, fixtures: [], files: {} };
	const stubs = {
		'../../test/lib/ahk-startup-fixture.cjs': {
			STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true },
			createStartupCodeFixture: (container, source) => {
				seen.fixtures.push([container, source]);
				const windows = path.join(container, 'windows');
				fs.mkdirSync(windows, { recursive: true });
				fs.writeFileSync(path.join(windows, APP), `a\n${api.POWERSHELL_CHECK}\n`);
				return { windows, close: () => seen.closed++ };
			},
			prepareStartupPersonalInclude: (...all) => seen.prepared.push(all)
		},
		child_process: {
			spawnSync: (command, argv, options) => {
				seen.spawns.push({ command, argv, options });
				const windows = options.cwd;
				seen.files.entry = fs.readFileSync(path.join(windows, APP), 'utf8');
				seen.files.wrapper = fs.readFileSync(
					path.join(windows, '.ergopti_keystroke_benchmark_4242.ahk'),
					'utf8'
				);
				if (report !== null) {
					const root = path.join(path.dirname(path.dirname(windows)), 'fixture');
					fs.writeFileSync(path.join(root, 'keystrokes.jsonl'), report);
				}
				return result;
			}
		}
	};
	const proc = fakeProcess({
		argv: ['node', 'x', ...args],
		platform,
		env: env ?? { ...process.env, ERGOPTI_AHK_EXE: ahk, KEPT: 'yes' }
	});
	return { seen, proc, ahk, load: () => load(SCRIPT, { stubs, process: proc, isMain }) };
}

test('on Windows the private driver is booted with the smoke variables and reported', async (t) => {
	const run = harness(t, { args: ['--rounds=2'], report: '{"a":1}\n' });
	await run.load().main();
	assert.deepEqual(run.proc.out, ['{"a":1}\n']);
	const [{ command, argv, options }] = run.seen.spawns;
	const windows = options.cwd;
	const scratch = path.dirname(path.dirname(windows));
	const fixture = path.join(scratch, 'fixture');
	assert.ok(path.basename(scratch).startsWith('ergopti-keystroke-benchmark-'));
	assert.deepEqual(run.seen.fixtures, [[path.join(scratch, 'code'), WINDOWS]]);
	assert.deepEqual(run.seen.prepared, [
		[windows, path.join(fixture, 'config').replace(/\\/g, '/')]
	]);
	assert.equal(command, run.ahk);
	assert.deepEqual(argv, [
		'/ErrorStdOut',
		path.join(windows, '.ergopti_keystroke_benchmark_4242.ahk')
	]);
	assert.equal(options.windowsHide, true);
	assert.equal(options.encoding, 'utf8');
	assert.equal(options.timeout, 180000);
	assert.deepEqual(options.env, {
		...run.proc.env,
		LOCALAPPDATA: fixture,
		ERGOPTI_STARTUP_SMOKE_DIR: fixture,
		ERGOPTI_STARTUP_SMOKE_LIVE_INPUT: '1',
		ERGOPTI_KEYSTROKE_REPORT: path.join(fixture, 'keystrokes.jsonl'),
		ERGOPTI_KEYSTROKE_ROUNDS: '2'
	});
	assert.equal(
		run.seen.files.wrapper,
		`\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := _KeystrokeBenchmark\n#Include ${APP}\n${BODY.replace(/^\uFEFF/, '')}`
	);
	assert.ok(run.seen.files.entry.includes(api.POWERSHELL_CHECK), 'Windows keeps the start check');
	assert.equal(run.seen.closed, 1);
	assert.equal(fs.existsSync(scratch), false);
});

test('under Wine on another system the start check is removed and wine is run', async (t) => {
	const run = harness(t, { args: ['--wine'], platform: 'linux' });
	await run.load().main();
	const [{ command, argv, options }] = run.seen.spawns;
	assert.equal(command, 'wine');
	assert.equal(argv[2].startsWith('Z:\\'), true);
	assert.equal(run.seen.files.entry, 'a\n\n');
	assert.equal(options.env.LOCALAPPDATA.startsWith('Z:\\'), true);
	assert.equal(options.env.ERGOPTI_STARTUP_SMOKE_DIR, options.env.LOCALAPPDATA);
	assert.equal(options.env.ERGOPTI_KEYSTROKE_REPORT.startsWith('Z:\\'), true);
	assert.equal(options.env.ERGOPTI_KEYSTROKE_ROUNDS, '4');
});

test('an unfinished benchmark is refused with what the driver said', async (t) => {
	const cases = [
		[{ status: 0 }, null, 'exit=0', 'no report was written'],
		[{ status: 2, stderr: 'bad', stdout: 'out' }, 'r', 'exit=2', 'bad'],
		[{ status: 3, stderr: '', stdout: 'out' }, 'r', 'exit=3', 'out'],
		[{ status: 0, error: new Error('slow') }, 'r', 'exit=0', 'slow']
	];
	for (const [result, report, exit, reason] of cases) {
		const run = harness(t, { result, report });
		await assert.rejects(run.load().main(), {
			message: `The driver did not finish the benchmark (${exit}): ${reason}`
		});
		assert.equal(run.seen.closed, 1);
		assert.equal(fs.existsSync(run.seen.fixtures[0][0]), false);
		assert.deepEqual(run.proc.out, []);
	}
});

test('it refuses another system without --wine, and a missing interpreter', async (t) => {
	const linux = harness(t, { platform: 'linux' });
	await assert.rejects(linux.load().main(), {
		message: 'This benchmark requires Windows, or Wine with --wine.'
	});
	const missing = harness(t, { ahkMissing: true });
	await assert.rejects(missing.load().main(), {
		message: 'AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.'
	});
	assert.equal(linux.seen.spawns.length + missing.seen.spawns.length, 0);
});

test('without ERGOPTI_AHK_EXE the default installation is looked for', async (t) => {
	const run = harness(t, { env: {} });
	const asked = [];
	const stubs = { fs: { ...fs, existsSync: (file) => (asked.push(file), false) } };
	await assert.rejects(load(SCRIPT, { stubs, process: run.proc }).main(), /is missing/);
	assert.deepEqual(asked, [api.DEFAULT_AHK]);
});

test('run as a script, an error is printed and fails the process', async (t) => {
	const bad = harness(t, { args: ['--nope'], isMain: true });
	const { errors } = bad.load();
	await until(() => errors.length === 1);
	assert.match(errors[0][0].message, /^Usage:/);
	assert.equal(bad.proc.exitCode, 1);
	const good = harness(t, { isMain: true });
	good.load();
	await until(() => good.proc.out.length === 1);
	assert.equal(good.proc.exitCode, undefined);
	const idle = harness(t);
	idle.load();
	assert.equal(idle.seen.spawns.length, 0);
});
