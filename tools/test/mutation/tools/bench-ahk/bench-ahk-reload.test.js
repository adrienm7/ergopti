// tools/test/mutation/tools/bench-ahk/bench-ahk-reload.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Tests
 * DESCRIPTION:
 * dev/bench-ahk-reload.cjs with fake processes and a fake private copy:
 * the command line, the private driver it builds, the two scripts it starts, a
 * compiled build, the failures and the report main() prints.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import scripts from '../../../../dev/ahk-reload-scripts.cjs';
import keystroke from '../../../../dev/bench-ahk-keystroke.cjs';
import {
	SCRIPT,
	APP,
	FILES,
	BUNDLE,
	ENTRY,
	stamp,
	healthyLog,
	healthyReport,
	harness,
	run
} from './lib/reload-machine.js';

const { load, fakeProcess, until } = loader;
const api = load(SCRIPT).exports;

test('the command line', () => {
	assert.deepEqual(api.parseArgs([]), {
		reloads: 5,
		every: 15,
		prepared: false,
		compiled: false,
		slowKeys: false,
		trace: false,
		noLoss: false,
		wine: false
	});
	const flags = ['--prepared', '--compiled', '--slow-keys', '--trace', '--no-loss', '--wine'];
	assert.deepEqual(api.parseArgs(['--reloads=1', '--every=1000', ...flags]), {
		reloads: 1,
		every: 1000,
		prepared: true,
		compiled: true,
		slowKeys: true,
		trace: true,
		noLoss: true,
		wine: true
	});
	assert.equal(api.parseArgs(['--reloads=50', '--every=1']).reloads, 50);
	const usage = {
		message:
			'Usage: [--reloads=1..50] [--every=1..1000] [--prepared] [--compiled] [--slow-keys] [--trace] [--no-loss] [--wine]'
	};
	for (const arg of [
		'--reloads=0',
		'--reloads=51',
		'--every=0',
		'--every=1001',
		'--reloads=',
		'--reloads=2x',
		'x--reloads=2',
		'--other',
		'prepared'
	])
		assert.throws(() => api.parseArgs([arg]), usage, arg);
});

test('a run starts the driver then the typist and reports every reload', async (t) => {
	const machine = harness(t);
	let altered = null;
	const result = await run(machine, { held: 'sc02a' }, (windows) => (altered = windows));
	const { seen } = machine;
	const { scratch, windows } = seen;
	assert.ok(path.basename(scratch).startsWith('ergopti-reload-benchmark-'));
	assert.equal(path.dirname(scratch), os.tmpdir());
	assert.deepEqual(seen.fixtures, [
		[path.join(scratch, 'code'), repoPaths.abs('ergoptia.windows'), { ownShared: true }]
	]);
	assert.equal(altered, windows);
	const fixture = path.join(scratch, 'fixture');
	const config = path.join(fixture, 'config');
	assert.deepEqual(seen.prepared, [[windows, config]]);
	assert.deepEqual(seen.files.paths, [
		`ConfigDirPath = "${config}"\n`,
		`ConfigDirPath = "${config}"\n`
	]);
	assert.match(seen.files.config, /ergopti_variant = "ergopti"/);
	assert.match(seen.files.config, /prepared_reload = false/);
	assert.equal(seen.files.entry, ENTRY, 'Windows changes no start');
	assert.equal(seen.files.driver, scripts.driverScript(APP, 5));
	assert.equal(seen.files.typist, scripts.typistScript(5, 15, 'sc02a'));
	const driver = path.join(windows, '.ergopti_reload_benchmark.ahk');
	assert.deepEqual(
		seen.spawns.map((spawn) => [spawn.command, spawn.argv]),
		[
			[machine.ahk, ['/ErrorStdOut', driver]],
			[machine.ahk, ['/ErrorStdOut', path.join(scratch, 'typist.ahk')]]
		]
	);
	const variables = {
		LOCALAPPDATA: fixture,
		ERGOPTI_RELOAD_BENCH_LEDGER: path.join(scratch, 'ledger'),
		ERGOPTI_RELOAD_BENCH_REPORT: path.join(scratch, 'report.txt')
	};
	for (const spawn of seen.spawns)
		assert.deepEqual(spawn.options, {
			cwd: windows,
			env: { ...machine.proc.env, ...variables },
			stdio: 'inherit'
		});
	assert.equal(seen.compiles.length, 0);
	assert.equal(result.gaps.length, 5);
	assert.deepEqual(result.phases[0], { exit_ms: 1100, boot_ms: 400 });
	assert.equal(result.log, healthyLog(5));
	assert.equal(result.typed, healthyReport(5));
	assert.equal(result.served, true);
	assert.equal(seen.closed, 1);
	assert.equal(fs.existsSync(scratch), false);
});

test('a typed key is not held by default, and a prepared reload is turned on', async (t) => {
	const machine = harness(t);
	await run(machine, { prepared: true });
	assert.equal(machine.seen.files.typist, scripts.typistScript(5, 15, ''));
	assert.match(machine.seen.files.config, /prepared_reload = true/);
});

test('under Wine the starts Wine lacks are removed and the paths are on drive Z', async (t) => {
	const machine = harness(t, { platform: 'linux' });
	await run(machine, { wine: true });
	assert.equal(machine.seen.files.entry, 'a\n\nif x {\n}\n');
	assert.equal(machine.seen.files.dialog, '\n');
	const [spawn] = machine.seen.spawns;
	assert.equal(spawn.command, 'wine');
	// Each program gets a folder of its own for its batch file.
	assert.match(spawn.argv[2], /\\run-[^\\]{6}\\run\.bat$/);
	for (const name of ['LOCALAPPDATA', 'ERGOPTI_RELOAD_BENCH_LEDGER', 'ERGOPTI_RELOAD_BENCH_REPORT'])
		assert.ok(spawn.options.env[name].startsWith('Z:\\'), name);
});

test('a shipped setting chosen elsewhere refuses the run and closes the copy', async (t) => {
	for (const [config, prepared, shipped] of [
		['x', false, 'ergopti_variant = "none"'],
		['ergopti_variant = "none" ergopti_variant = "none"', false, 'ergopti_variant = "none"'],
		['ergopti_variant = "none"', true, 'prepared_reload = false']
	]) {
		const machine = harness(t, { config });
		const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'reload-seam-'));
		t.after(() => fs.rmSync(scratch, { recursive: true, force: true }));
		assert.throws(() => machine.load().exports.createDriver(scratch, { prepared, wine: false }), {
			message: `« ${shipped} » is chosen elsewhere now; this seam must follow.`
		});
		assert.equal(machine.seen.closed, 1);
	}
});

test('createDriver returns the copy and its folder, preparing nothing by default', (t) => {
	const machine = harness(t, { config: 'ergopti_variant = "none"\n' });
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'reload-driver-'));
	t.after(() => fs.rmSync(scratch, { recursive: true, force: true }));
	const made = machine.load().exports.createDriver(scratch, { wine: false });
	assert.equal(made.fixture, path.join(scratch, 'fixture'));
	assert.equal(made.code.windows, machine.seen.windows);
	assert.equal(
		fs.readFileSync(path.join(made.fixture, 'config/autohotkey/config.toml'), 'utf8'),
		'ergopti_variant = "ergopti"\n'
	);
	assert.equal(machine.seen.closed, 0);
});

test('it needs Windows or Wine, and an interpreter', async (t) => {
	await assert.rejects(run(harness(t, { platform: 'linux' })), {
		message: 'This benchmark requires Windows, or Wine with --wine.'
	});
	const missing = harness(t, { env: { ERGOPTI_AHK_EXE: '/no/such/ahk' } });
	await assert.rejects(run(missing), { message: 'AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.' });
	assert.equal(missing.seen.fixtures.length, 0);
	const asked = [];
	const proc = fakeProcess({ platform: 'win32', env: {} });
	const stubs = { 'node:fs': { ...fs, existsSync: (file) => (asked.push(file), false) } };
	await assert.rejects(
		load(SCRIPT, { stubs, process: proc }).exports.runReloads({ wine: false }),
		/is missing/
	);
	assert.deepEqual(asked, [keystroke.DEFAULT_AHK]);
});

test('a compiled run stamps the copy, compiles it and runs the executable', async (t) => {
	for (const wine of [false, true]) {
		const machine = harness(t);
		await run(machine, { compiled: true, wine });
		const { seen, ahk } = machine;
		const driver = path.join(seen.windows, '.ergopti_reload_benchmark.ahk');
		const exe = driver.replace(/ahk$/, 'exe');
		const look = (file) => keystroke.interpreterPath(file, wine);
		const args = ['/in', look(driver), '/out', look(exe), '/base', look(ahk), '/silent'];
		assert.deepEqual(seen.compiles, [
			{
				command: wine ? 'wine' : 'compiler.exe',
				argv: wine ? ['compiler.exe', ...args] : args,
				options: { encoding: 'utf8', timeout: 300000 }
			}
		]);
		assert.deepEqual(seen.files.build, [
			['bundle_inventory.ahk', 'inventory'],
			['static_bundle.zip', 'zip-bytes']
		]);
		assert.equal(seen.files.module, 'v := "0.0.0-bench" . "0.0.0-bench"\nc := "bench" . "bench"\n');
		if (!wine) {
			assert.deepEqual([seen.spawns[0].command, seen.spawns[0].argv], [exe, ['/ErrorStdOut']]);
			assert.equal(seen.spawns[1].command, ahk);
		}
	}
});

test('a compiled run refuses a missing tool, an unstamped module or a failed build', async (t) => {
	const needs = { message: '--compiled needs ERGOPTI_AHK2EXE and ERGOPTI_STATIC_BUNDLE.' };
	for (const drop of ['ERGOPTI_AHK2EXE', 'ERGOPTI_STATIC_BUNDLE']) {
		const machine = harness(t);
		delete machine.proc.env[drop];
		await assert.rejects(run(machine, { compiled: true }), needs);
		assert.equal(machine.seen.closed, 1);
		assert.equal(fs.existsSync(machine.seen.scratch), false);
	}
	await assert.rejects(run(harness(t, { module: 'plain' }), { compiled: true }), {
		message: `${BUNDLE} is stamped elsewhere now.`
	});
	await assert.rejects(
		run(harness(t, { compile: { status: 0, error: new Error('slow') } }), { compiled: true }),
		{ message: 'slow' }
	);
	await assert.rejects(
		run(harness(t, { compile: { status: 2, stdout: 'o', stderr: 'e' } }), { compiled: true }),
		{
			message: 'The driver did not compile (2):\noe'
		}
	);
	await assert.rejects(
		run(harness(t, { writes: false, compile: { status: 0, stdout: '', stderr: '' } }), {
			compiled: true
		}),
		{
			message: 'The driver did not compile (0):\n'
		}
	);
});

test('the log is the unified files in name order, the errors file left out', async (t) => {
	const [first, ...rest] = healthyLog(5).split('\n');
	const machine = harness(t, {
		unsorted: true,
		logs: {
			[`${FILES.unified_prefix}2.log`]: rest.join('\n'),
			[`${FILES.unified_prefix}1.log`]: first,
			[`${FILES.errors_prefix}1.log`]: 'errors',
			[`x${FILES.unified_prefix}0.log`]: 'other'
		}
	});
	assert.equal((await run(machine)).log, healthyLog(5));
});

test('an unfinished run shows the last warnings, the early log and the dialogs', async (t) => {
	const noisy = [];
	for (let line = 1; line <= 30; line++) noisy.push(`[ERROR] e${line}`);
	noisy.push('[INFO] dull', '[WARNING] w', '[Lifecycle] l');
	const dialogs = [];
	for (let line = 1; line <= 30; line++) dialogs.push(`x ${line} d${line}`);
	const report = [
		'd 5 same',
		'd 6 same',
		'x 7 other',
		'x t a 7 b',
		'p 1',
		'xd 1 no',
		...dialogs
	].join('\n');
	const machine = harness(t, { end: false, log: noisy.join('\n'), report, driverExit: 7 });
	const kept = [
		...noisy.filter((line) => !line.includes('dull')).slice(-25),
		'same',
		'other',
		'x t a 7 b'
	];
	for (let line = 1; line <= 22; line++) kept.push(`d${line}`);
	await assert.rejects(run(machine), {
		message: `The driver did not complete its reloads before the deadline; the first process: ended with 7.\n${kept.join('\n')}`
	});
	assert.equal(machine.seen.closed, 1);
	const boot = Array.from({ length: 30 }, (_, line) => `b${line + 1}`);
	const early = harness(t, {
		end: false,
		log: '[ERROR] e',
		report: '',
		driverExit: null,
		bootstrap: boot.join('\n')
	});
	await assert.rejects(run(early), {
		message: `The driver did not complete its reloads before the deadline; the first process: still running.\n${boot.slice(-25).join('\n')}`
	});
	const silent = harness(t, { end: false, logs: null, report: '' });
	await assert.rejects(run(silent), {
		message:
			'The driver did not complete its reloads before the deadline; the first process: ended with 7.\n'
	});
});

test('a typist that cannot start fails the run', async (t) => {
	await assert.rejects(run(harness(t, { spawnFails: true })), { message: 'no spawn' });
});

test('a count of gaps or of log pairs that differs is refused', async (t) => {
	await assert.rejects(run(harness(t, { report: healthyReport(4) })), {
		message: /^5 reloads left 4 gaps and 5 log pairs:\n.*Reload requested by menu\n/
	});
	await assert.rejects(run(harness(t, { log: healthyLog(3) })), {
		message: /^5 reloads left 5 gaps and 3 log pairs:\n/
	});
});

test('healthy reloads print one line each and the longest stages', async (t) => {
	const stage = (name, wall) =>
		`${stamp(59, 0)} [INFO] Boot stage '${name}' resources: wall=${wall} ms`;
	const extra = [stage('low', 1), stage('high', 9), stage('high', 11), stage('high', 100)];
	for (let index = 0; index < 15; index++) extra.push(stage(`mid${index}`, 2 + index / 100));
	const machine = harness(t, { reloads: 2, args: ['--reloads=2'], log: healthyLog(2, extra) });
	await machine.load().main();
	const gap = { raw: 0, lost: 0, unfocused: 0, asked: false };
	const phase = { exit_ms: 1100, boot_ms: 400 };
	assert.deepEqual(
		machine.logs.filter((line) => line.startsWith('{')).map((line) => JSON.parse(line)),
		[
			{ unserved_ms: 10020, ...gap, ...phase },
			{ unserved_ms: 10000, ...gap, ...phase }
		]
	);
	const at = machine.logs.indexOf('The longest stages of these boots, median:');
	const stages = machine.logs.slice(at + 1);
	assert.equal(stages.length, 15);
	assert.equal(stages[0], '  11.0 ms  high');
	assert.equal(stages[1], '  2.1 ms  mid14');
	assert.equal(stages.at(-1), '  2.0 ms  mid1');
});

test('a lost key, a slow reload and a slow press are explained', async (t) => {
	const long = 'L'.repeat(300);
	// Reload 0 loses a key; 1 is slow to serve with none lost; 2 is just fast enough;
	// 3 has a press that waits 200 ms; 4 one that waits 199 ms.
	const report = [
		'c 1 115',
		'c 2 233',
		'r 100 2026-12-24T10:00:00.000Z',
		'p 110',
		'c 120 233',
		'p 130',
		'r 1000 2026-12-24T10:00:10.000Z',
		'p 2119',
		'c 2120 233',
		'r 3000 2026-12-24T10:00:20.000Z',
		'p 4118',
		'c 4119 233',
		'r 5000 2026-12-24T10:00:30.000Z',
		'p 5010',
		'c 5210 233',
		'r 5300 2026-12-24T10:00:40.000Z',
		'p 5310',
		'c 5509 233'
	].join('\n');
	const steps = [];
	for (let index = 0; index < 4; index++)
		steps.push(`${stamp(index * 10, 20)} [ERROR] ${long}${index}`);
	const press = `${stamp(30, 100)} meanwhile ${long}`;
	const alarm = `${stamp(50, 500)} [WARNING] Keyboard hook stall`;
	const held = `${stamp(50, 400)} ${long}`;
	const log = healthyLog(5, [...steps, press, held, alarm]);
	const machine = harness(t, { report, log });
	await machine.load().main();
	const printed = machine.logs;
	const start = (index) =>
		printed.findIndex(
			(line) => line.startsWith('{') && line === printed.filter((l) => l.startsWith('{'))[index]
		);
	const block = (index) =>
		printed.slice(
			start(index) + 1,
			index < 4 ? start(index + 1) : printed.indexOf('The longest stages of these boots, median:')
		);
	assert.equal(JSON.parse(printed[0]).lost, 1);
	assert.equal(block(0)[0], '  p10 C20 p30');
	assert.equal(block(0)[1], '  What the drivers did, and where they fell silent:');
	assert.ok(block(0).includes(`    ${steps[0].slice(0, 200)}`));
	assert.equal(
		block(0).some((line) => line.startsWith('  A press waited')),
		false
	);
	assert.equal(
		block(1)[0],
		'  What the drivers did, and where they fell silent:',
		'unserved 2000 ms, nothing lost'
	);
	assert.ok(block(1).includes(`    ${steps[1].slice(0, 200)}`));
	assert.deepEqual(block(2), [], 'unserved 1999 ms');
	const waited = block(3).indexOf('  A press waited 200 ms, 10 ms after the request:');
	assert.ok(waited >= 0);
	assert.ok(
		block(3)
			.slice(waited + 1)
			.includes(`    ${press.slice(0, 200)}`)
	);
	assert.deepEqual(block(4), ['Presses lost: 1 in 5 reloads.'], 'a 199 ms press is fast');
	assert.deepEqual(
		printed.slice(printed.indexOf('The longest stages of these boots, median:') + 1),
		[`The driver held a key:\n  ${alarm}\n  Before it:`, `    ${held.slice(0, 200)}`]
	);
});

test('a reload without recorded steps prints none', async (t) => {
	const log = healthyLog(5).replaceAll('Reload requested by menu', 'asked');
	const report = healthyReport(5).replaceAll(/^c \d\d+ 233$/gm, (line) => `${line}\np 1`);
	const machine = harness(t, { log, report });
	await machine.load().main();
	assert.equal(
		machine.logs.some((line) => line.includes('What the drivers did')),
		false
	);
});

test('a prepared run that fell back or did not complete is refused', async (t) => {
	const complete = `${stamp(55, 0)} the prepared driver asks for the keys: everything is prepared`;
	const fallback = `${stamp(55, 1)} The prepared reload started again as an ordinary one: x`;
	const five = [complete, complete, complete, complete, complete];
	const ok = harness(t, { args: ['--prepared'], log: healthyLog(5, five) });
	await ok.load().main();
	assert.equal(ok.logs.filter((line) => line.startsWith('{')).length, 5);
	for (const [extra, message, shown] of [
		[five.slice(1), '0 of 5 reloads fell back, 4 were prepared to the end:', five.slice(1)],
		[
			[...five, fallback],
			'1 of 5 reloads fell back, 5 were prepared to the end:',
			[...five, fallback]
		]
	]) {
		const machine = harness(t, {
			args: ['--prepared'],
			log: healthyLog(5, [...extra, 'unrelated'])
		});
		await assert.rejects(machine.load().main(), { message: `${message}\n${shown.join('\n')}` });
	}
	const ordinary = harness(t);
	await ordinary.load().main();
	assert.ok(ordinary.logs.length > 5, 'without --prepared nothing is required');
});

test('run as a script, an error is printed and fails the process', async (t) => {
	const bad = harness(t, { args: ['--nope'], isMain: true });
	bad.load();
	await until(() => bad.errors.length === 1);
	assert.match(bad.errors[0].message, /^Usage:/);
	assert.equal(bad.proc.exitCode, 1);
	const idle = harness(t);
	idle.load();
	assert.equal(idle.seen.fixtures.length, 0);
});

/** A trace module that records its calls and reports one loss. */
function fakeTracing(calls, lost) {
	return {
		TRACE_SUFFIX: '.keys',
		traceKeys: (windows) => calls.push(['traceKeys', windows]),
		traceFunctions: () => '; traced\n',
		slowKeys: (windows) => calls.push(['slowKeys', windows]),
		describeLosses: (typed, trace) => {
			calls.push(['describe', typed, trace]);
			return ['the loss'];
		},
		lostPresses: () => lost
	};
}

test('--trace marks the copy, appends the trace functions and tells each loss', async (t) => {
	const calls = [];
	const machine = harness(t, { args: ['--trace'], tracing: fakeTracing(calls, [10]) });
	await machine.load().main();
	assert.equal(machine.seen.files.driver, `${scripts.driverScript(APP, 5)}; traced\n`);
	assert.deepEqual(
		calls.map(([name]) => name),
		['traceKeys', 'describe']
	);
	assert.equal(calls[0][1], machine.seen.windows);
	assert.equal(calls[1][2], '', 'no driver wrote a trace');
	assert.ok(machine.logs.includes('A press came out nowhere:\nthe loss'));
});

test('--slow-keys slows the keys of the copy, and nothing is traced', async (t) => {
	const calls = [];
	const machine = harness(t, { args: ['--slow-keys'], tracing: fakeTracing(calls, []) });
	await machine.load().main();
	assert.deepEqual(calls, [['slowKeys', machine.seen.windows]]);
	assert.equal(machine.seen.files.driver, scripts.driverScript(APP, 5));
	assert.ok(machine.logs.includes('Presses lost: 0 in 5 reloads.'));
});

test('--no-loss fails a run that lost a press, and only that one', async (t) => {
	for (const [args, lost, code] of [
		[['--no-loss'], [10], 1],
		[['--no-loss'], [], undefined],
		[[], [10], undefined]
	]) {
		const machine = harness(t, { args, tracing: fakeTracing([], lost) });
		await machine.load().main();
		assert.equal(machine.proc.exitCode, code, `${args} ${lost.length}`);
	}
});
