// tools/test/mutation/tools/bench-ahk/bench-ahk-startup.test.js

/**
 * ==============================================================================
 * MODULE: Startup Benchmark Tests
 * DESCRIPTION:
 * tools/dev/bench-ahk-startup.cjs with a fake interpreter, clock and private
 * copy: every boot it makes, the files of its fixture, the records it prints,
 * the AI-off interleave, the profile passes, the failures and the cleanup.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import identifiers from '../../../../lib/identifiers.cjs';
import AppDirs from '../../../lib/app-dirs.cjs';

const { load, fakeProcess, until, TOOLS } = loader;
const SCRIPT = 'dev/bench-ahk-startup.cjs';
const APP = identifiers.app.ahk;
const WINDOWS = path.resolve(TOOLS, '..', 'apps/ergoptia/src/windows');
const PUMP = 'while !TickExpired(_StartupSmokePumpStarted, 650)';
const BROWSER = 'if _DriverStartupSmokeDir == ""\n\tWebView_BeginBrowserWarmup()';
const ENTRY = `Boot() {\n}\nBusy() {\n}\n${PUMP}\n${BROWSER}\n`;
const api = load(SCRIPT).exports;

test('the fixture paths come from the application folders', () => {
	assert.deepEqual(api.benchmarkFixturePaths('/f'), {
		pathsFile: path.join('/f', ...AppDirs.segments('config.windows', 'windows', 'paths_file')),
		logDir: path.join('/f', ...AppDirs.segments('logs.windows', 'windows'))
	});
});

test('the command line and its defaults', () => {
	const defaults = {
		configArg: undefined,
		samples: 3,
		warmup: 1,
		menuLatency: false,
		webviewWarmup: false,
		aiOffInterleave: false,
		profile: false
	};
	assert.deepEqual(api.parseArgs([]), defaults);
	assert.deepEqual(
		api.parseArgs(['--config-dir=c', '--samples=1', '--warmup=0', '--menu-latency']),
		{
			...defaults,
			configArg: '--config-dir=c',
			samples: 1,
			warmup: 0,
			menuLatency: true
		}
	);
	assert.deepEqual(api.parseArgs(['--webview-warmup', '--ai-off-interleave']), {
		...defaults,
		webviewWarmup: true,
		aiOffInterleave: true
	});
	assert.deepEqual(api.parseArgs(['--profile']), { ...defaults, profile: true, menuLatency: true });
	assert.equal(api.parseArgs(['--samples=100', '--warmup=10']).samples, 100);
	assert.equal(api.parseArgs(['--warmup=10']).warmup, 10);
	const usage = {
		message:
			'Usage: [--config-dir=<existing configuration folder>] [--samples=3] [--warmup=1] [--menu-latency] [--webview-warmup] [--ai-off-interleave] [--profile]'
	};
	for (const args of [['x'], ['--samples'], ['--samples=1', '--samples=2'], ['--profile=1']])
		assert.throws(() => api.parseArgs(args), usage, args.join(' '));
	for (const value of ['0', '101', '1.5', 'x'])
		assert.throws(() => api.parseArgs([`--samples=${value}`]), {
			message: '--samples must be an integer from 1 to 100.'
		});
	for (const value of ['-1', '11', '0.5', 'x'])
		assert.throws(() => api.parseArgs([`--warmup=${value}`]), {
			message: '--warmup must be an integer from 0 to 10.'
		});
	for (const args of [
		['--profile', '--ai-off-interleave'],
		['--profile', '--warmup=0']
	])
		assert.throws(() => api.parseArgs(args), {
			message: '--profile needs a warm-up boot, and one version of the driver.'
		});
});

test('the summary leaves the warm-up out and takes the middle of sorted times', () => {
	const run = (elapsed_ms, warmup = false) => ({ elapsed_ms, warmup });
	assert.deepEqual(api.summarizeSamples([run(1, true), run(100), run(9), run(30), run(20)]), {
		samples: 4,
		warmup: 1,
		median_ms: 25,
		max_ms: 100,
		min_ms: 9
	});
	assert.equal(api.summarizeSamples([run(5), run(1), run(100)]).median_ms, 5);
	assert.throws(() => api.summarizeSamples([]), { message: 'No measured sample to summarize.' });
});

/**
 * A fake machine for one run of main().
 * @param {object} t The test.
 * @param {object} [options]
 */
function harness(t, options = {}) {
	const {
		args = [],
		platform = 'win32',
		ahkMissing = false,
		entry = ENTRY,
		durations = [],
		outcome = () => ({ status: 0 }),
		logLines = () => ['[BootProfile] x'],
		forwarder = true,
		scratchAs,
		env,
		isMain = false
	} = options;
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'startup-test-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true }));
	const ahk = path.join(home, 'ahk.exe');
	if (!ahkMissing) fs.writeFileSync(ahk, '');
	const seen = { boots: [], used: [], prepared: [], closed: 0, fixtures: [], removed: [] };
	let clock = 0;
	const proc = fakeProcess({
		argv: ['node', 'x', ...args],
		platform,
		env: env ?? { ERGOPTI_AHK_EXE: ahk, KEPT: 'k' }
	});
	const logs = [];
	const stubs = {
		'./lib/ahk-used-config.cjs': {
			writeUsedConfiguration: (folder, windows) => {
				seen.used.push([folder, windows]);
				fs.mkdirSync(folder, { recursive: true });
				for (const file of [
					'config.toml',
					'metrics/m',
					'logs/l',
					'a/cache/c',
					'metricsx/k',
					'xcache'
				]) {
					fs.mkdirSync(path.dirname(path.join(folder, file)), { recursive: true });
					fs.writeFileSync(path.join(folder, file), file);
				}
			}
		},
		'../test/lib/ahk-startup-fixture.cjs': {
			STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true },
			createStartupCodeFixture: (container, source) => {
				seen.fixtures.push([container, source]);
				const windows = path.join(container, 'windows');
				fs.mkdirSync(path.join(windows, '_generated'), { recursive: true });
				fs.writeFileSync(path.join(windows, APP), entry);
				seen.windows = windows;
				return { windows, close: () => seen.closed++ };
			},
			prepareStartupPersonalInclude: (...all) => seen.prepared.push(all)
		},
		child_process: {
			spawnSync: (command, argv, spawnOptions) => {
				const index = seen.boots.length;
				const wrapper = argv[1];
				const fixture = spawnOptions.env.LOCALAPPDATA;
				const { pathsFile, logDir } = api.benchmarkFixturePaths(fixture);
				const variant = path.join(seen.windows, '_generated', 'ai_off', 'ai', 'graph.ahk');
				seen.boots.push({
					command,
					argv,
					options: spawnOptions,
					wrapper: fs.readFileSync(wrapper, 'utf8'),
					paths: fs.readFileSync(pathsFile, 'utf8'),
					entry: fs.readFileSync(path.join(seen.windows, APP), 'utf8'),
					variant: fs.existsSync(variant) ? fs.readFileSync(variant, 'utf8') : null,
					config: fs.readdirSync(path.join(fixture, 'config'), { recursive: true }).sort()
				});
				fs.mkdirSync(logDir, { recursive: true });
				const name = scratchLogName(options.newLogs ? index : 0);
				fs.appendFileSync(path.join(logDir, name), `${logLines(index).join('\r\n')}\r\n`);
				fs.writeFileSync(path.join(logDir, 'other.log'), '[ERROR] not the driver');
				fs.writeFileSync(path.join(logDir, 'xErgoptia_1.log'), '[ERROR] not the driver');
				if (wrapper.includes('_prepare_') && forwarder) {
					fs.mkdirSync(path.dirname(variant), { recursive: true });
					fs.writeFileSync(variant, 'forwarder');
				}
				const report = /Report := "([^"]*)"/.exec(seen.boots[index].wrapper);
				if (report) fs.writeFileSync(report[1], `Boot\t5\t4\t1\nBusy\t${index}\t1\t900\n`);
				clock += durations[index] ?? 100;
				return outcome(index);
			}
		}
	};
	if (scratchAs) stubs.fs = { ...fs, mkdtempSync: () => scratchAs(home) };
	const run = () =>
		load(SCRIPT, {
			stubs,
			process: proc,
			isMain,
			globals: {
				console: { log: (line) => logs.push(line), error: (error) => seen.removed.push(error) },
				performance: { now: () => clock }
			}
		});
	return { seen, proc, logs, ahk, home, run };
}

const scratchLogName = (index) => `Ergoptia_${index + 1}.log`;
const records = (logs) => logs.map((line) => JSON.parse(line));

test('each sample boots its own fixture with a used configuration', async (t) => {
	const run = harness(t, { args: ['--samples=2'], durations: [900.6, 100.4, 300] });
	await run.run().main();
	const [first, second] = run.seen.boots;
	const scratch = path.dirname(path.dirname(run.seen.windows));
	assert.ok(path.basename(scratch).startsWith('ergopti-startup-benchmark-'));
	assert.deepEqual(run.seen.used, [[path.join(scratch, 'used-config'), WINDOWS]]);
	assert.deepEqual(run.seen.fixtures, [[path.join(scratch, 'code'), WINDOWS]]);
	assert.equal(run.seen.boots.length, 3);
	const fixture = path.join(scratch, '0');
	const wrapper = path.join(run.seen.windows, '.ergopti_startup_benchmark_4242.ahk');
	assert.equal(first.command, run.ahk);
	assert.deepEqual(first.argv, ['/ErrorStdOut', wrapper]);
	assert.deepEqual(first.options, {
		cwd: run.seen.windows,
		windowsHide: true,
		encoding: 'utf8',
		timeout: 90000,
		env: {
			ERGOPTI_AHK_EXE: run.ahk,
			KEPT: 'k',
			LOCALAPPDATA: fixture,
			ERGOPTI_STARTUP_SMOKE_DIR: fixture
		}
	});
	assert.equal(second.options.env.LOCALAPPDATA, path.join(scratch, '1'));
	assert.equal(first.wrapper, `\uFEFF#Requires AutoHotkey v2.0+\n#Include ${APP}\n`);
	assert.equal(first.paths, `ConfigDirPath = "${path.join(fixture, 'config')}"\n`);
	assert.equal(first.entry, ENTRY, 'the entry keeps its pump');
	assert.deepEqual(first.config, ['a', 'config.toml', 'metricsx', 'metricsx/k', 'xcache']);
	assert.deepEqual(run.seen.prepared[0], [run.seen.windows, path.join(fixture, 'config')]);
	const shown = records(run.logs);
	assert.deepEqual(shown[0], {
		sample: 0,
		graph: null,
		elapsed_ms: 901,
		smoke_pump_ms: 650,
		cache: 'independent',
		cache_events: [],
		warmup: true,
		timing: ['[BootProfile] x']
	});
	assert.equal(shown[1].warmup, false);
	assert.equal(shown[1].elapsed_ms, 100);
	assert.deepEqual(shown[3], { samples: 2, warmup: 1, median_ms: 200, max_ms: 300, min_ms: 100 });
	assert.equal(shown.length, 4);
	assert.equal(run.seen.closed, 1);
	assert.equal(fs.existsSync(wrapper), false);
	assert.equal(fs.existsSync(scratch), false);
});

test('menu latency drops the pump, reuses one fixture and reads only new log lines', async (t) => {
	const given = fs.mkdtempSync(path.join(os.tmpdir(), 'startup-config-'));
	t.after(() => fs.rmSync(given, { recursive: true, force: true }));
	fs.writeFileSync(path.join(given, 'mine.toml'), 'x');
	const run = harness(t, {
		args: [`--config-dir=${given}`, '--menu-latency', '--samples=1', '--warmup=1'],
		logLines: (index) =>
			index === 0
				? [
						'Registry parse cache built',
						'Active locale fr cache retained',
						'Hotstring cache ready',
						'[Perf] a',
						'[WebView] b',
						'[MetricsFilters] c',
						'[Other] d',
						'ERROR plain'
					]
				: ['[BootProfile] second']
	});
	await run.run().main();
	assert.equal(run.seen.used.length, 0);
	const [first, second] = run.seen.boots;
	assert.equal(first.entry, ENTRY.replace('650', '0'));
	assert.equal(path.basename(first.options.env.LOCALAPPDATA), 'reload');
	assert.equal(second.options.env.LOCALAPPDATA, first.options.env.LOCALAPPDATA);
	assert.deepEqual(first.config, ['mine.toml']);
	const shown = records(run.logs);
	assert.deepEqual(shown[0].cache_events, [
		'Registry parse cache built',
		'Active locale fr cache retained',
		'Hotstring cache ready'
	]);
	assert.deepEqual(shown[0].timing, ['[Perf] a', '[WebView] b', '[MetricsFilters] c']);
	assert.equal(shown[0].cache, 'cold');
	assert.equal(shown[0].smoke_pump_ms, 0);
	assert.equal(shown[1].cache, 'reused');
	assert.deepEqual(shown[1].timing, ['[BootProfile] second']);
	assert.deepEqual(shown[1].cache_events, []);
	assert.ok(fs.existsSync(path.join(given, 'mine.toml')), 'the given folder is only read');
});

test('a relative configuration folder is resolved', async (t) => {
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'startup-relative-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true }));
	// Relative to the working folder, yet below a folder of this test.
	const missing = path.relative(process.cwd(), path.join(home, 'missing'));
	const run = harness(t, { args: [`--config-dir=${missing}`] });
	await assert.rejects(run.run().main(), (error) => error.path === path.resolve(missing));
});

test('the browser warm-up is run in the private copy when asked', async (t) => {
	const run = harness(t, { args: ['--webview-warmup', '--samples=1', '--warmup=0'] });
	await run.run().main();
	assert.equal(run.seen.boots[0].entry, ENTRY.replace(BROWSER, 'WebView_BeginBrowserWarmup()'));
	assert.equal(run.seen.boots.length, 1);
});

test('a moved seam refuses the run', async (t) => {
	for (const [flag, entry, message] of [
		[
			'--menu-latency',
			'x',
			'The private onboarding-pump seam changed; refusing misleading timings.'
		],
		[
			'--menu-latency',
			`${PUMP}\n${PUMP}`,
			'The private onboarding-pump seam changed; refusing misleading timings.'
		],
		[
			'--webview-warmup',
			'x',
			'The private browser warm-up seam changed; refusing misleading timings.'
		],
		[
			'--webview-warmup',
			`${BROWSER}\n${BROWSER}`,
			'The private browser warm-up seam changed; refusing misleading timings.'
		]
	]) {
		const run = harness(t, { args: [flag], entry });
		await assert.rejects(run.run().main(), { message });
		assert.equal(run.seen.boots.length, 0);
		assert.equal(run.seen.closed, 1);
	}
});

test('the AI-off interleave prepares once, then alternates and pairs the graphs', async (t) => {
	// prepare, then (full, off), (off, full), (full, off), (off, full)
	const durations = [5000, 900, 800, 500, 530, 700, 690, 400, 480];
	const run = harness(t, { args: ['--ai-off-interleave', '--samples=3'], durations });
	await run.run().main();
	const [prepare, ...boots] = run.seen.boots;
	assert.equal(path.basename(prepare.argv[1]), '.ergopti_startup_benchmark_prepare_4242.ahk');
	assert.equal(
		prepare.wrapper,
		`\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := _BenchAiOffSelect\n#Include ${APP}\n_BenchAiOffSelect(*) {\n\tif !AiOffVariant_Refresh()\n\t\tthrow Error("the AI-off variant was not selected")\n}\n`
	);
	assert.equal(path.basename(prepare.options.env.LOCALAPPDATA), 'prepare');
	assert.deepEqual(
		boots.map((boot) => path.basename(boot.options.env.LOCALAPPDATA)),
		['0-full', '0-off', '1-off', '1-full', '2-full', '2-off', '3-off', '3-full']
	);
	assert.deepEqual(
		boots.map((boot) => boot.variant),
		[null, 'forwarder', 'forwarder', null, null, 'forwarder', 'forwarder', null]
	);
	const shown = records(run.logs);
	assert.equal(shown.length, 8 + 3, 'the preparation boot is not printed');
	assert.deepEqual(Object.keys(shown[8]), [
		'graph',
		'samples',
		'warmup',
		'median_ms',
		'max_ms',
		'min_ms'
	]);
	assert.deepEqual(
		[shown[8].samples, shown[8].warmup, shown[8].max_ms, shown[8].min_ms],
		[3, 1, 700, 480]
	);
	assert.equal(shown[8].graph, 'full');
	assert.equal(shown[9].graph, 'off');
	// Measured pairs: (off 500, full 530), (full 700, off 690), (off 400, full 480).
	assert.deepEqual([shown[8].median_ms, shown[9].median_ms], [530, 500]);
	assert.deepEqual(shown[10], { paired_saved_ms_median: 30 });
	assert.equal(fs.existsSync(prepare.argv[1]), false);
});

test('two pairs are summarised by the mean of their middle savings', async (t) => {
	const durations = [1, 1, 1, 900, 100, 50, 90];
	const run = harness(t, { args: ['--ai-off-interleave', '--samples=2'], durations });
	await run.run().main();
	// (off 900, full 100) saves -800; (full 50, off 90) saves -40.
	assert.deepEqual(records(run.logs).at(-1), { paired_saved_ms_median: -420 });
});

test('a preparation that selects nothing is refused', async (t) => {
	const run = harness(t, { args: ['--ai-off-interleave'], forwarder: false });
	await assert.rejects(run.run().main(), {
		message: 'The preparation boot did not select the AI-off variant: is the AI or the agent on?'
	});
	assert.equal(run.seen.boots.length, 1);
});

test('the profile counts on the warm-up, then times the measured boots', async (t) => {
	const run = harness(t, { args: ['--profile', '--samples=2'] });
	await run.run().main();
	const [warm, measured] = run.seen.boots;
	const scratch = path.dirname(path.dirname(run.seen.windows));
	assert.ok(
		warm.wrapper.startsWith(
			'\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := (*) => __BootProfileMark.Write()\n#Include '
		)
	);
	assert.ok(warm.wrapper.includes(`Report := "${path.join(scratch, 'profile.tsv')}"`));
	assert.ok(warm.entry.includes('__BootProfileMark("Busy")'));
	assert.ok(warm.entry.includes('__BootProfileMark("Boot")'));
	assert.equal(measured.entry.includes('__BootProfileMark("Busy")'), false, '900 calls is busy');
	assert.ok(measured.entry.includes('__BootProfileMark("Boot")'));
	const [total, own] = run.logs.slice(-2);
	assert.equal(
		total,
		'Costliest functions, total time:\n     5.0 ms      1 call(s)  Boot\n     2.0 ms    900 call(s)  Busy'
	);
	assert.equal(
		own,
		'Costliest functions, own time:\n     4.0 ms      1 call(s)  Boot\n     1.0 ms    900 call(s)  Busy'
	);
	assert.equal(run.logs.length, 6);
});

test('a failed boot and a logged error fail the run and clean up', async (t) => {
	const cases = [
		[{ outcome: () => ({ status: 4, stderr: 'why' }) }, 'Sample 0 failed (exit=4): why'],
		[
			{ outcome: () => ({ status: 4, stderr: '', stdout: 'said' }) },
			'Sample 0 failed (exit=4): said'
		],
		[
			{ outcome: () => ({ status: 0, error: new Error('gone') }) },
			'Sample 0 failed (exit=0): gone'
		],
		[
			{ logLines: () => ['a [ERROR] b'] },
			'Sample 0 logged a startup error; it is not a performance success.'
		],
		[
			{ logLines: () => ['[FATAL]'] },
			'Sample 0 logged a startup error; it is not a performance success.'
		]
	];
	for (const [options, message] of cases) {
		const run = harness(t, options);
		await assert.rejects(run.run().main(), { message });
		assert.equal(run.seen.closed, 1);
		assert.equal(fs.existsSync(path.dirname(run.seen.fixtures[0][0])), false);
		assert.equal(
			fs.existsSync(path.join(run.seen.windows, '.ergopti_startup_benchmark_4242.ahk')),
			false
		);
	}
});

test('cleanup is refused outside the owned temporary folder', async (t) => {
	for (const [parent, prefix] of [
		['home', 'ergopti-startup-benchmark-'],
		['tmp', 'not-owned-']
	]) {
		// Only the folder made here is ever removed: a path computed by the script
		// under test could be the temporary folder of the whole machine.
		let made = null;
		t.after(() => made && fs.rmSync(made, { recursive: true, force: true }));
		const scratchAs = (home) =>
			(made = fs.mkdtempSync(path.join(parent === 'home' ? home : os.tmpdir(), prefix)));
		const run = harness(t, { args: ['--samples=1', '--warmup=0'], scratchAs });
		await assert.rejects(run.run().main(), {
			message: 'Refusing cleanup outside the owned temporary fixture.'
		});
		assert.ok(fs.existsSync(path.join(made, 'code')), 'nothing was removed');
	}
});

test('it refuses other systems and a missing interpreter before any work', async (t) => {
	const linux = harness(t, { platform: 'linux' });
	await assert.rejects(linux.run().main(), { message: 'This benchmark requires Windows.' });
	const missing = harness(t, { ahkMissing: true });
	await assert.rejects(missing.run().main(), {
		message: 'AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.'
	});
	assert.equal(missing.seen.fixtures.length, 0);
	const asked = [];
	const proc = fakeProcess({ argv: ['n', 'x'], platform: 'win32', env: {} });
	const stubs = { fs: { ...fs, existsSync: (file) => (asked.push(file), false) } };
	await assert.rejects(load(SCRIPT, { stubs, process: proc }).main(), /is missing/);
	assert.deepEqual(asked, ['C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe']);
});

test('run as a script, an error is printed and fails the process', async (t) => {
	const bad = harness(t, { args: ['--nope'], isMain: true });
	bad.run();
	await until(() => bad.seen.removed.length === 1);
	assert.match(bad.seen.removed[0].message, /^Usage:/);
	assert.equal(bad.proc.exitCode, 1);
	const idle = harness(t);
	idle.run();
	assert.equal(idle.seen.fixtures.length, 0);
});
