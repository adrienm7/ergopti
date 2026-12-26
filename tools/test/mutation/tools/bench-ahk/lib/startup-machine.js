// tools/test/mutation/tools/bench-ahk/lib/startup-machine.js

/**
 * ==============================================================================
 * MODULE: Startup Benchmark Fake Machine
 * DESCRIPTION:
 * The fake interpreter, clock and private copy the startup benchmark tests run on.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import loader from '../../lib/load.cjs';
import identifiers from '../../../../../lib/product/identifiers.cjs';
import products from '../../../../../lib/product/products.cjs';

const { load, fakeProcess } = loader;
const SCRIPT = 'dev/ahk/bench-ahk-startup.cjs';
const APP = identifiers.app.ahk;
const STEM = products.manifest.products.app.current.file_stem;
const PUMP = 'while !TickExpired(_StartupSmokePumpStarted, 650)';
const BROWSER = 'if _DriverStartupSmokeDir == ""\n\tWebView_BeginBrowserWarmup()';
const ENTRY = `Boot() {\n}\nBusy() {\n}\n${PUMP}\n${BROWSER}\n`;

const api = load(SCRIPT).exports;

const scratchLogName = (index) => `${STEM}_${index + 1}.log`;

/** The interpreter: records each boot, writes its log and takes its time. */
function fakeBoot(seen, clock, { newLogs, logLines, forwarder, durations, outcome }) {
	return (command, argv, spawnOptions) => {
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
		const name = scratchLogName(newLogs ? index : 0);
		fs.appendFileSync(path.join(logDir, name), `${logLines(index).join('\r\n')}\r\n`);
		fs.writeFileSync(path.join(logDir, 'other.log'), '[ERROR] not the driver');
		fs.writeFileSync(path.join(logDir, `x${STEM}_1.log`), '[ERROR] not the driver');
		if (wrapper.includes('_prepare_') && forwarder) {
			fs.mkdirSync(path.dirname(variant), { recursive: true });
			fs.writeFileSync(variant, 'forwarder');
		}
		const report = /Report := "([^"]*)"/.exec(seen.boots[index].wrapper);
		if (report) fs.writeFileSync(report[1], `Boot\t5\t4\t1\nBusy\t${index}\t1\t900\n`);
		clock.now += durations[index] ?? 100;
		return outcome(index);
	};
}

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
	const clock = { now: 0 };
	const proc = fakeProcess({
		argv: ['node', 'x', ...args],
		platform,
		env: env ?? { ERGOPTI_AHK_EXE: ahk, KEPT: 'k' }
	});
	const logs = [];
	const stubs = {
		'../lib/ahk-used-config.cjs': {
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
		'../../test/lib/ahk-startup-fixture.cjs': {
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
			spawnSync: fakeBoot(seen, clock, {
				newLogs: options.newLogs,
				logLines,
				forwarder,
				durations,
				outcome
			})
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
				performance: { now: () => clock.now }
			}
		});
	return { seen, proc, logs, ahk, home, run };
}

export { SCRIPT, APP, PUMP, BROWSER, ENTRY, api, harness };
