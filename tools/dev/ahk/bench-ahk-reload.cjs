// tools/dev/ahk/bench-ahk-reload.cjs

/**
 * ==============================================================================
 * MODULE: The Keys A Reload Leaves Unserved
 * DESCRIPTION:
 * Boots the real Windows driver in a private copy, lets it reload several times
 * and types one key every few milliseconds meanwhile, in a window of its own.
 * Prints, for each reload, how long the key came out untransformed, and how many
 * presses never came out at all.
 *
 * FEATURES & RATIONALE:
 * 1. The user's view. The driver's own log line says when its hooks are in
 *    place; only a key that arrives says what happened to the ones before.
 * 2. No smoke mode: a smoke boot skips the single-owner gate and the exit gates,
 *    which are the reload being measured.
 * 3. The key is one the Ergopti emulation changes, so « served » needs the hook
 *    and the layout. A key held back while the old driver exits is counted lost.
 * 4. Report only, unless --no-loss. It takes the keyboard of its session: quit the installed
 *    driver first, and run it on a machine nobody types on.
 *
 * Usage: node bench-ahk-reload.cjs [--reloads=5] [--every=15] [--prepared] [--compiled] [--slow-keys] [--trace] [--no-loss] [--wine]
 *   --every is the pause between two presses, in ms.
 *   --prepared turns script.prepared_reload on: the next driver boots beside this one.
 *   --compiled reloads the driver as users run it, one executable: ERGOPTI_AHK2EXE names
 *   the compiler and ERGOPTI_STATIC_BUNDLE the archive that build_static_bundle.py writes.
 *   --slow-keys makes each key take 100 ms, as on a PC short of processor.
 *   --no-loss fails when a press came out nowhere.
 *   --trace says what the drivers did with the keys around each lost press.
 *   ERGOPTI_AHK_EXE names AutoHotkey64.exe when it is not installed by default.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { app } = require('../../lib/product/identifiers.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const AppDirs = require('../../test/lib/app-dirs.cjs');
const { benchmarkFixturePaths } = require('./bench-ahk-startup.cjs');
const { median } = require('./bench-ahk-compare.cjs');
const { readStages } = require('../lib/ahk-boot-profile.cjs');
const {
	describeKeys,
	beforeStalls,
	reloadSteps,
	slowestPress,
	describeReload,
	readGaps,
	readPhases,
	servesAtTheEnd,
	unexpectedReloads
} = require('./ahk-reload-report.cjs');
const { describeDesktop } = require('./ahk-reload-desktop.cjs');
const { driverScript, typistScript } = require('./ahk-reload-scripts.cjs');
const {
	describeLosses,
	lostPresses,
	slowKeys,
	readTrace,
	traceFunctions,
	traceKeys
} = require('./ahk-reload-trace.cjs');
const {
	DEFAULT_AHK,
	interpreterPath,
	launchCommand,
	POWERSHELL_CHECK,
	removeStart,
	writeConfiguration
} = require('./bench-ahk-keystroke.cjs');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude,
	STARTUP_SCRATCH_REMOVAL
} = require('../../test/lib/ahk-startup-fixture.cjs');

const DEFAULT_RELOADS = 5;
const MAX_RELOADS = 50;
const EVIDENCE_LINES = 25;
// Windows lets a key through after 300 ms by default; a little less is worth a look.
const SLOW_PRESS_MS = 200;
// A reload is over within a second and a half on a busy machine.
const SLOW_RELOAD_MS = 2000;
const SHOWN_LINE = 200;
const SHOWN_STAGES = 15;
const DEFAULT_PRESS_MS = 15;
const MAX_PRESS_MS = 1000;
const FLAGS = ['--prepared', '--compiled', '--slow-keys', '--trace', '--no-loss', '--wine'];
const COMPILE_TIMEOUT_MS = 300_000;
const BUNDLE_MODULE = 'core/lifecycle/engine/bundle.ahk';
// The statement that reveals the driver's tray icon.
const TRAY_ICON = '\n\t\tA_IconHidden := false';
// A driver run from its sources may reload by itself to change its AI graph; the
// executable users run never does. One such reload more made the count meaningless.
const SELF_RELOAD = [
	'\n\tif IsSet(AiOffVariant_ScheduleRefresh)\n\t\tAiOffVariant_ScheduleRefresh()',
	'core/lifecycle/engine/lifecycle.ahk'
];
// Wine lacks what these call. Each would end in an error report, and a report
// still being written refuses the reload.
const WINE_REFUSES = [
	[POWERSHELL_CHECK],
	['\nKeyboardHookGuard_Start()'],
	['\n\t_ErrorDialog_Open(Record)', 'diagnostics/ui/error_dialog.ahk']
];

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{reloads: number, every: number, prepared: boolean, compiled: boolean, slowKeys: boolean, trace: boolean, noLoss: boolean, wine: boolean}}
 */
function parseArgs(args) {
	const options = { reloads: DEFAULT_RELOADS, every: DEFAULT_PRESS_MS };
	const limits = { reloads: MAX_RELOADS, every: MAX_PRESS_MS };
	for (const arg of args) {
		const [, name, value] = /^--(reloads|every)=(\d+)$/.exec(arg) || [];
		if (name && Number(value) >= 1 && Number(value) <= limits[name]) options[name] = Number(value);
		else if (!FLAGS.includes(arg))
			throw new Error(
				`Usage: [--reloads=1..${MAX_RELOADS}] [--every=1..${MAX_PRESS_MS}] [--prepared] [--compiled] [--slow-keys] [--trace] [--no-loss] [--wine]`
			);
	}
	const given = (name) => args.includes(`--${name}`);
	return {
		...options,
		prepared: given('prepared'),
		compiled: given('compiled'),
		slowKeys: given('slow-keys'),
		trace: given('trace'),
		noLoss: given('no-loss'),
		wine: given('wine')
	};
}

/**
 * Turns settings on that the shipped configuration leaves off.
 * @param {string} file The private configuration.
 * @param {boolean} prepared Whether a reload prepares the next driver.
 */
function chooseSettings(file, prepared) {
	let text = fs.readFileSync(file, 'utf8');
	// The setup wizard chooses the layout. With the Ergopti emulation the pressed key
	// types another letter while it is served.
	const changes = [['ergopti_variant = "none"', 'ergopti_variant = "ergopti"']];
	if (prepared) changes.push(['prepared_reload = false', 'prepared_reload = true']);
	for (const [shipped, chosen] of changes) {
		if (text.split(shipped).length !== 2)
			throw new Error(`« ${shipped} » is chosen elsewhere now; this seam must follow.`);
		text = text.replace(shipped, chosen);
	}
	fs.writeFileSync(file, text);
}

/**
 * Builds a private copy of the driver with its own configuration, ready to boot as
 * a user's driver does.
 * @param {string} scratch An empty folder this copy owns.
 * @param {{prepared?: boolean, wine: boolean}} options Whether a reload prepares the
 *   next driver, and whether AutoHotkey runs under Wine.
 * @returns {{code: {windows: string, close: () => void}, fixture: string}}
 *   `fixture` is its application-data folder.
 */
function createDriver(scratch, { prepared = false, wine }) {
	const code = createStartupCodeFixture(
		path.join(scratch, 'code'),
		repoPaths.abs('ergoptia.windows'),
		// The driver keeps its compiled hotstrings there. Another test that runs the same
		// checkout would write them again, and this boot with them.
		{ ownShared: true }
	);
	try {
		const fixture = path.join(scratch, 'fixture');
		const config = writeConfiguration(fixture, wine);
		prepareStartupPersonalInclude(code.windows, config);
		chooseSettings(path.join(fixture, 'config', 'autohotkey', 'config.toml'), prepared);
		// Outside smoke mode, a driver run from its sources reads this file beside them,
		// and a compiled one in its application folder.
		const { logDir } = benchmarkFixturePaths(fixture);
		for (const folder of [path.join(code.windows, '_generated'), path.dirname(logDir)]) {
			fs.mkdirSync(folder, { recursive: true });
			fs.writeFileSync(path.join(folder, 'paths.toml'), `ConfigDirPath = "${config}"\n`);
		}
		removeStart(code.windows, ...SELF_RELOAD);
		if (wine) for (const start of WINE_REFUSES) removeStart(code.windows, ...start);
		return { code, fixture };
	} catch (error) {
		code.close();
		throw error;
	}
}

/**
 * What a failed run leaves to read: the driver's last warnings and life-cycle
 * lines, the dialogs the typist met and what became of its keys.
 * @param {string} log The driver's log.
 * @param {string} report The typist's report.
 * @param {string} logDir Its folder, which also holds what a driver says before its log opens.
 * @returns {string}
 */
function evidence(log, report, logDir) {
	const lines = log.split(/\r?\n/).filter((line) => /\[(ERROR|WARNING)\]|\[Lifecycle\]/.test(line));
	const dialogs = new Set(
		(report.match(/^[dx] .*$/gm) || []).map((line) => line.replace(/^. \d+ /, ''))
	);
	const early = path.join(logDir, AppDirs.data.logs.files.bootstrap_log);
	if (fs.existsSync(early)) lines.push(...fs.readFileSync(early, 'utf8').split(/\r?\n/));
	// The last lines whatever their level: a driver that falls silent says where.
	const last = log.trimEnd().split(/\r?\n/).slice(-EVIDENCE_LINES);
	return [
		...lines.slice(-EVIDENCE_LINES),
		...[...dialogs].slice(0, EVIDENCE_LINES),
		describeKeys(report),
		'The last lines of the log:',
		...last
	].join('\n');
}

/**
 * Waits for a child to end.
 * @param {import('node:child_process').ChildProcess} child
 * @returns {Promise<void>}
 */
function ended(child) {
	return new Promise((resolve, reject) => {
		child.once('exit', resolve);
		child.once('error', reject);
	});
}

/**
 * Compiles the script that runs the driver, with the archive a release embeds.
 * @param {string} script Beside the driver's sources, where FileInstall looks.
 * @param {string} ahk The interpreter the executable is made from.
 * @param {boolean} wine
 * @returns {string} The executable.
 */
function compileDriver(script, ahk, wine) {
	const { ERGOPTI_AHK2EXE: compiler, ERGOPTI_STATIC_BUNDLE: bundle } = process.env;
	if (!compiler || !bundle)
		throw new Error('--compiled needs ERGOPTI_AHK2EXE and ERGOPTI_STATIC_BUNDLE.');
	const build = path.join(path.dirname(script), 'build');
	fs.mkdirSync(build, { recursive: true });
	fs.copyFileSync(bundle, path.join(build, 'static_bundle.zip'));
	// What the driver checks the extracted archive against, written beside it.
	const inventory = 'bundle_inventory.ahk';
	fs.copyFileSync(path.join(path.dirname(bundle), inventory), path.join(build, inventory));
	// A build without an identity installs its files again at each boot.
	const identity = path.join(path.dirname(script), BUNDLE_MODULE);
	const source = fs.readFileSync(identity, 'utf8');
	const stamped = source
		.replaceAll('__BUNDLE_VERSION__', '0.0.0-bench')
		.replaceAll('__BUNDLE_COMMIT__', 'bench');
	if (stamped === source) throw new Error(`${BUNDLE_MODULE} is stamped elsewhere now.`);
	fs.writeFileSync(identity, stamped);
	const executable = script.replace(/\.ahk$/, '.exe');
	const [command, ...first] = wine ? ['wine', compiler] : [compiler];
	const files = { '/in': script, '/out': executable, '/base': path.resolve(ahk) };
	const args = Object.entries(files).flatMap(([name, file]) => [name, interpreterPath(file, wine)]);
	const run = spawnSync(command, [...first, ...args, '/silent'], {
		encoding: 'utf8',
		timeout: COMPILE_TIMEOUT_MS
	});
	if (run.error) throw run.error;
	if (run.status !== 0 || !fs.existsSync(executable))
		throw new Error(`The driver did not compile (${run.status}):\n${run.stdout}${run.stderr}`);
	return executable;
}

/**
 * The driver's own log of the whole run.
 * @param {string} logDir
 * @returns {string} "" without a log.
 */
function readLog(logDir) {
	// A driver that ended before it opened its log leaves none.
	if (!fs.existsSync(logDir)) return '';
	const { unified_prefix: unified, errors_prefix: errors } = AppDirs.data.logs.files;
	return fs
		.readdirSync(logDir)
		.filter((name) => name.startsWith(unified) && !name.startsWith(errors))
		.sort()
		.map((name) => fs.readFileSync(path.join(logDir, name), 'utf8'))
		.join('\n');
}

/**
 * Runs the driver through its reloads while the typist presses the key.
 * @param {{reloads: number, every: number, prepared: boolean, wine: boolean, compiled?: boolean, trace?: boolean, held?: string}} options
 *   What the command line gives, and the key typistScript holds.
 * @param {(windows: string) => void} [alter] Changes the private copy of the driver
 *   before it starts.
 * @returns {Promise<{gaps: object[], phases: object[], log: string, typed: string, trace: string, served: boolean}>}
 */
async function runReloads(
	{ reloads, every, prepared, wine, compiled = false, trace = false, held = '' },
	alter = () => {}
) {
	if (!wine && process.platform !== 'win32')
		throw new Error('This benchmark requires Windows, or Wine with --wine.');
	const ahk = process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK;
	if (!fs.existsSync(ahk)) throw new Error('AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.');
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reload-benchmark-'));
	const { code, fixture } = createDriver(scratch, { prepared, wine });
	try {
		// Wine's taskbar takes the focus, and the next press, when a tray icon appears.
		if (wine) removeStart(code.windows, TRAY_ICON);
		if (trace) traceKeys(code.windows);
		alter(code.windows);
		const driver = path.join(code.windows, '.ergopti_reload_benchmark.ahk');
		const typist = path.join(scratch, 'typist.ahk');
		fs.writeFileSync(driver, driverScript(app.ahk, reloads) + (trace ? traceFunctions() : ''));
		fs.writeFileSync(typist, typistScript(reloads, every, held));
		const ledger = path.join(scratch, 'ledger');
		const report = path.join(scratch, 'report.txt');
		const variables = {
			LOCALAPPDATA: interpreterPath(fixture, wine),
			ERGOPTI_RELOAD_BENCH_LEDGER: interpreterPath(ledger, wine),
			ERGOPTI_RELOAD_BENCH_REPORT: interpreterPath(report, wine)
		};
		const executable = compiled && compileDriver(driver, ahk, wine);
		const start = (program) => {
			const folder = fs.mkdtempSync(path.join(scratch, 'run-'));
			const { command, args } = launchCommand({ scratch: folder, wine, ...program }, variables);
			return spawn(command, args, {
				cwd: code.windows,
				env: { ...process.env, ...variables },
				stdio: 'inherit'
			});
		};
		// The first driver ends at the first reload; the typist outlives them all.
		let firstEnd = 'still running';
		const startedAt = Date.now();
		start(executable ? { ahk: executable } : { ahk, wrapper: driver }).once('exit', (code) => {
			firstEnd = `ended with ${code} after ${Date.now() - startedAt} ms`;
		});
		await ended(start({ ahk, wrapper: typist }));
		const { logDir } = benchmarkFixturePaths(fixture);
		const log = readLog(logDir);
		const typed = fs.readFileSync(report, 'utf8');
		if (!fs.existsSync(`${ledger}.end`))
			throw new Error(
				`The driver did not complete its reloads before the deadline: ` +
					`${fs.existsSync(ledger) ? fs.statSync(ledger).size : 0} of ${reloads} asked for; ` +
					`the first process: ${firstEnd}.\n` +
					[evidence(log, typed, logDir), ...(wine ? [describeDesktop()] : [])].join('\n')
			);
		const gaps = readGaps(typed);
		const phases = readPhases(log);
		if (gaps.length !== reloads || phases.length !== reloads)
			throw new Error(
				`${reloads} reloads left ${gaps.length} gaps and ${phases.length} log pairs:\n` +
					unexpectedReloads(log).join('\n')
			);
		return { gaps, phases, log, typed, trace: readTrace(ledger), served: servesAtTheEnd(typed) };
	} finally {
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

async function main() {
	const options = parseArgs(process.argv.slice(2));
	const { gaps, phases, log, typed, trace } = await runReloads(
		options,
		options.slowKeys ? slowKeys : undefined
	);
	// A reload that fell back to the ordinary one would be measured as a prepared one.
	const lines = log.split(/\r?\n/).filter((line) => /prepared (?:driver|reload)/.test(line));
	const fallbacks = lines.filter((line) => line.includes('started again as an ordinary one'));
	const complete = lines.filter((line) =>
		line.includes('asks for the keys: everything is prepared')
	);
	if (options.prepared && (fallbacks.length > 0 || complete.length !== options.reloads))
		throw new Error(
			`${fallbacks.length} of ${options.reloads} reloads fell back, ` +
				`${complete.length} were prepared to the end:\n${lines.join('\n')}`
		);
	const steps = reloadSteps(log);
	gaps.forEach((gap, index) => {
		console.log(JSON.stringify({ ...gap, ...phases[index] }));
		if (gap.lost !== 0) console.log(`  ${describeReload(typed, index)}`);
		if ((gap.lost !== 0 || gap.unserved_ms >= SLOW_RELOAD_MS) && steps[index]) {
			console.log('  What the drivers did, and where they fell silent:');
			steps[index].forEach((line) => console.log(`    ${line.slice(0, SHOWN_LINE)}`));
		}
		const { wait_ms: wait, at_ms: at, lines: meanwhile } = slowestPress(typed, log, index);
		if (wait < SLOW_PRESS_MS) return;
		console.log(`  A press waited ${wait} ms, ${at} ms after the request:`);
		meanwhile.forEach((line) => console.log(`    ${line.slice(0, SHOWN_LINE)}`));
	});
	if (options.trace)
		for (const loss of describeLosses(typed, trace))
			console.log(`A press came out nowhere:\n${loss}`);
	const lost = lostPresses(typed).length;
	console.log(`Presses lost: ${lost} in ${gaps.length} reloads.`);
	if (options.noLoss && lost > 0) process.exitCode = 1;
	const stages = Map.groupBy(readStages(log), ([stage]) => stage);
	console.log('The longest stages of these boots, median:');
	[...stages]
		.map(([stage, times]) => [median(times.map(([, wall]) => wall)), stage])
		.sort(([a], [b]) => b - a)
		.slice(0, SHOWN_STAGES)
		.forEach(([wall, stage]) => console.log(`  ${wall.toFixed(1)} ms  ${stage}`));
	log
		.split(/\r?\n/)
		.filter((line) => line.includes('[Bundle]'))
		.forEach((line) => console.log(`  ${line.slice(0, SHOWN_LINE)}`));
	for (const lines of beforeStalls(log)) {
		const alarm = lines.pop();
		console.log(`The driver held a key:\n  ${alarm}\n  Before it:`);
		lines.forEach((line) => console.log(`    ${line.slice(0, SHOWN_LINE)}`));
	}
}

module.exports = { createDriver, parseArgs, runReloads };

if (require.main === module) {
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}
