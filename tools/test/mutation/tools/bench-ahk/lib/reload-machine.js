// tools/test/mutation/tools/bench-ahk/lib/reload-machine.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Fake Machine
 * DESCRIPTION:
 * The fake private copy, interpreter and compiler the reload benchmark tests
 * run on, with the logs and reports of healthy reloads.
 * ==============================================================================
 */

import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import loader from '../../lib/load.cjs';
import identifiers from '../../../../../lib/product/identifiers.cjs';
import AppDirs from '../../../../lib/app-dirs.cjs';
import startup from '../../../../../dev/ahk/bench-ahk-startup.cjs';
import keystroke from '../../../../../dev/ahk/bench-ahk-keystroke.cjs';

const { load, fakeProcess } = loader;
const SCRIPT = 'dev/ahk/bench-ahk-reload.cjs';
const APP = identifiers.app.ahk;
const FILES = AppDirs.data.logs.files;
const DIALOG = 'diagnostics/ui/error_dialog.ahk';
const BUNDLE = 'core/lifecycle/engine/bundle.ahk';
const LIFECYCLE = 'core/lifecycle/engine/lifecycle.ahk';
const SELF_RELOAD =
	'\n\tif IsSet(AiOffVariant_ScheduleRefresh)\n\t\tAiOffVariant_ScheduleRefresh()\n';
const TRAY = '\n\t\tA_IconHidden := false';
const ENTRY = `a\n${keystroke.POWERSHELL_CHECK}\nKeyboardHookGuard_Start()\nif x {${TRAY}\n}\n`;

const stamp = (second, ms) =>
	`2026-12-24 10:00:${String(second).padStart(2, '0')}:${String(ms).padStart(3, '0')}`;

/** The log of reloads that each end 1500 ms after their request, 400 of them booting. */
function healthyLog(count, extra = []) {
	const lines = [];
	for (let index = 0; index < count; index++) {
		const second = index * 10;
		lines.push(
			`${stamp(second, 0)} [INFO] Reload requested by menu`,
			`${stamp(second, 10)} [INFO] Exit requested: reason=Reload`,
			`${stamp(second + 1, 510)} [INFO] Keys served again now, 400 ms after the previous driver ended.`
		);
	}
	return [...lines, ...extra].join('\n');
}

/** A report whose reloads lose nothing and answer fast. */
function healthyReport(count) {
	const lines = ['c 1 115'];
	for (let index = 0; index < count; index++) {
		const tick = (index + 1) * 10000;
		lines.push(
			`r ${tick} 2026-12-24T10:00:${String(index * 10).padStart(2, '0')}.000Z`,
			`p ${tick + 10}`,
			`c ${tick + 20} 233`
		);
	}
	return lines.join('\n');
}

/** Reads one file of a folder of the private copy. */
const read = (folder, file) => fs.readFileSync(path.join(folder, file), 'utf8');

/** The compiler: records what it is given and writes the executable. */
function fakeCompiler(seen, { writes, compile }) {
	return (command, argv, spawnOptions) => {
		seen.compiles.push({ command, argv, options: spawnOptions });
		const folder = path.dirname(path.join(seen.windows, '.ergopti_reload_benchmark.ahk'));
		seen.files.build = fs
			.readdirSync(path.join(folder, 'build'))
			.sort()
			.map((name) => [name, read(path.join(folder, 'build'), name)]);
		seen.files.module = read(folder, BUNDLE);
		if (writes) fs.writeFileSync(path.join(folder, '.ergopti_reload_benchmark.exe'), 'exe');
		return compile;
	};
}

/** The interpreter: the first start is the driver, the next the typist. */
function fakeSpawn(seen, { log, logFiles, report, end, driverExit, spawnFails, bootstrap }) {
	return (command, argv, spawnOptions) => {
		const child = new EventEmitter();
		const index = seen.spawns.push({ command, argv, options: spawnOptions }) - 1;
		const fixture = path.join(seen.scratch, 'fixture');
		const { logDir } = startup.benchmarkFixturePaths(fixture);
		if (index === 0) {
			seen.files.entry = read(seen.windows, APP);
			seen.files.dialog = read(seen.windows, DIALOG);
			seen.files.driver = read(seen.windows, '.ergopti_reload_benchmark.ahk');
			seen.files.typist = read(seen.scratch, 'typist.ahk');
			seen.files.config = read(fixture, 'config/autohotkey/config.toml');
			seen.files.paths = [
				read(seen.windows, '_generated/paths.toml'),
				read(path.dirname(logDir), 'paths.toml')
			];
			if (driverExit !== null) queueMicrotask(() => child.emit('exit', driverExit));
			return child;
		}
		if (logFiles !== null) {
			fs.mkdirSync(logDir, { recursive: true });
			for (const [name, text] of Object.entries(
				logFiles ?? { [`${FILES.unified_prefix}1.log`]: log }
			))
				fs.writeFileSync(path.join(logDir, name), text);
		}
		if (bootstrap !== null) {
			fs.mkdirSync(logDir, { recursive: true });
			fs.writeFileSync(path.join(logDir, FILES.bootstrap_log), bootstrap);
		}
		fs.writeFileSync(path.join(seen.scratch, 'report.txt'), report);
		if (end) fs.writeFileSync(path.join(seen.scratch, 'ledger.end'), 'done');
		setImmediate(() =>
			spawnFails ? child.emit('error', new Error('no spawn')) : child.emit('exit', 0)
		);
		return child;
	};
}

/** The options of one fake machine, each with what a healthy run has. */
function settings(options) {
	const {
		reloads = 5,
		platform = 'win32',
		args = [],
		log = healthyLog(reloads),
		logs: logFiles,
		report = healthyReport(reloads),
		end = true,
		entry = ENTRY,
		dialog = '\n\t_ErrorDialog_Open(Record)\n',
		module = 'v := "__BUNDLE_VERSION__" . "__BUNDLE_VERSION__"\nc := "__BUNDLE_COMMIT__" . "__BUNDLE_COMMIT__"\n',
		compile = { status: 0 },
		writes = true,
		env,
		driverExit = 7,
		spawnFails = false,
		bootstrap = null,
		config = null,
		isMain = false,
		unsorted = false,
		tracing = null
	} = options;
	return {
		platform,
		args,
		log,
		logFiles,
		report,
		end,
		entry,
		dialog,
		module,
		compile,
		writes,
		env,
		driverExit,
		spawnFails,
		bootstrap,
		config,
		isMain,
		unsorted,
		tracing
	};
}

/** The temporary folder holding the interpreter, the bundle and its inventory. */
function hostFiles(t) {
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'reload-test-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true }));
	const ahk = path.join(home, 'ahk.exe');
	const bundle = path.join(home, 'zip');
	fs.writeFileSync(ahk, '');
	fs.writeFileSync(bundle, 'zip-bytes');
	fs.writeFileSync(path.join(home, 'bundle_inventory.ahk'), 'inventory');
	return { ahk, bundle };
}

/** The startup fixture: writes the private copy's sources and records its calls. */
function fakeFixture(seen, { entry, dialog, module }) {
	return {
		STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true },
		createStartupCodeFixture: (container, source, extra) => {
			seen.fixtures.push([container, source, extra]);
			const windows = path.join(container, 'windows');
			for (const [file, text] of [
				[APP, entry],
				[DIALOG, dialog],
				[BUNDLE, module],
				[LIFECYCLE, SELF_RELOAD]
			]) {
				fs.mkdirSync(path.dirname(path.join(windows, file)), { recursive: true });
				fs.writeFileSync(path.join(windows, file), text);
			}
			seen.windows = windows;
			seen.scratch = path.dirname(container);
			return { windows, close: () => seen.closed++ };
		},
		prepareStartupPersonalInclude: (...all) => seen.prepared.push(all)
	};
}

/** What the benchmark's require() gets instead of the real modules. */
function machineStubs(seen, options) {
	const { config, unsorted, tracing } = options;
	const stubs = {
		'../../test/lib/ahk-startup-fixture.cjs': fakeFixture(seen, options),
		'./ahk-reload-desktop.cjs': { describeDesktop: () => 'THE DESKTOP' },
		'node:child_process': {
			spawnSync: fakeCompiler(seen, options),
			spawn: fakeSpawn(seen, options)
		}
	};
	if (config) {
		stubs['./bench-ahk-keystroke.cjs'] = {
			...keystroke,
			writeConfiguration: (fixture) => {
				fs.mkdirSync(path.join(fixture, 'config', 'autohotkey'), { recursive: true });
				fs.writeFileSync(path.join(fixture, 'config', 'autohotkey', 'config.toml'), config);
				return 'CONFIG';
			}
		};
	}
	if (tracing) stubs['./ahk-reload-trace.cjs'] = tracing;
	// A folder listing in no particular order, as some file systems give it.
	if (unsorted)
		stubs['node:fs'] = { ...fs, readdirSync: (...all) => fs.readdirSync(...all).reverse() };
	return stubs;
}

/**
 * A fake machine: the private copy, the interpreter and the compiler.
 * @param {object} t The test.
 * @param {object} [options]
 */
function harness(t, options = {}) {
	const machine = settings(options);
	const { platform, args, env, isMain } = machine;
	const { ahk, bundle } = hostFiles(t);
	const seen = { spawns: [], compiles: [], fixtures: [], prepared: [], closed: 0, files: {} };
	const proc = fakeProcess({
		argv: ['node', 'x', ...args],
		platform,
		env: env ?? {
			ERGOPTI_AHK_EXE: ahk,
			ERGOPTI_AHK2EXE: 'compiler.exe',
			ERGOPTI_STATIC_BUNDLE: bundle,
			KEPT: 'k'
		}
	});
	const stubs = machineStubs(seen, machine);
	const logs = [];
	const errors = [];
	const loaded = () =>
		load(SCRIPT, {
			stubs,
			process: proc,
			isMain,
			globals: { console: { log: (line) => logs.push(line), error: (error) => errors.push(error) } }
		});
	return { seen, proc, ahk, bundle, logs, errors, load: loaded };
}

const run = (machine, options = {}, alter) =>
	machine
		.load()
		.exports.runReloads({ reloads: 5, every: 15, prepared: false, wine: false, ...options }, alter);

export { SCRIPT, APP, FILES, BUNDLE, ENTRY, stamp, healthyLog, healthyReport, harness, run };
