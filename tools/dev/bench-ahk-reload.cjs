// tools/dev/bench-ahk-reload.cjs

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
 * 4. Report only. It takes the keyboard of its session: quit the installed
 *    driver first, and run it on a machine nobody types on.
 *
 * Usage: node bench-ahk-reload.cjs [--reloads=5] [--every=15] [--prepared] [--compiled] [--wine]
 *   --every is the pause between two presses, in ms.
 *   --prepared turns script.prepared_reload on: the next driver boots beside this one.
 *   --compiled reloads the driver as users run it, one executable: ERGOPTI_AHK2EXE names
 *   the compiler and ERGOPTI_STATIC_BUNDLE the archive that build_static_bundle.py writes.
 *   ERGOPTI_AHK_EXE names AutoHotkey64.exe when it is not installed by default.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { app } = require('../lib/identifiers.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const AppDirs = require('../test/lib/app-dirs.cjs');
const { benchmarkFixturePaths } = require('./bench-ahk-startup.cjs');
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
} = require('../test/lib/ahk-startup-fixture.cjs');

const DEFAULT_RELOADS = 5;
const MAX_RELOADS = 50;
// A reload is asked once the slices that follow a boot are over.
const SETTLE_MS = 4000;
const EVIDENCE_LINES = 25;
const DEFAULT_PRESS_MS = 15;
const MAX_PRESS_MS = 1000;
const FLAGS = ['--prepared', '--compiled', '--wine'];
const COMPILE_TIMEOUT_MS = 300_000;
const LAST_KEYS = 5;
// Longer than a reload's boot, shorter than the time the last driver stays.
const HOLD_MS = 3000;
const HOLD_SETTLE_MS = 300;
const RELOAD_TIMEOUT_MS = 30_000;
// Both scripts end themselves after this, whatever the driver refuses: a benchmark
// leaves no driver behind.
const LIFETIME_MS = (reloads) => (reloads + 2) * RELOAD_TIMEOUT_MS;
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
 * @returns {{reloads: number, every: number, prepared: boolean, compiled: boolean, wine: boolean}}
 */
function parseArgs(args) {
	const options = { reloads: DEFAULT_RELOADS, every: DEFAULT_PRESS_MS };
	const limits = { reloads: MAX_RELOADS, every: MAX_PRESS_MS };
	for (const arg of args) {
		const [, name, value] = /^--(reloads|every)=(\d+)$/.exec(arg) || [];
		if (name && Number(value) >= 1 && Number(value) <= limits[name]) options[name] = Number(value);
		else if (!FLAGS.includes(arg))
			throw new Error(
				`Usage: [--reloads=1..${MAX_RELOADS}] [--every=1..${MAX_PRESS_MS}] [--prepared] [--compiled] [--wine]`
			);
	}
	const given = (name) => args.includes(`--${name}`);
	return {
		...options,
		prepared: given('prepared'),
		compiled: given('compiled'),
		wine: given('wine')
	};
}

/**
 * The script that runs the driver and has it reload itself. The successor runs
 * the same script, so the count is kept in a file.
 * @param {string} entry The driver's entry file name.
 * @param {number} reloads How many reloads to ask for.
 * @returns {string}
 */
function driverScript(entry, reloads) {
	return `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_ReloadBenchTick, 100)
SetTimer(() => ProcessClose(ProcessExist()), -${LIFETIME_MS(reloads)})
#Include ${entry}
_ReloadBenchTick() {
	static ReadySince := 0
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	if !ReadySince
		ReadySince := A_TickCount
	if A_TickCount - ReadySince < ${SETTLE_MS}
		return
	SetTimer(_ReloadBenchTick, 0)
	Ledger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")
	Done := FileExist(Ledger) ? StrLen(FileRead(Ledger)) : 0
	if Done >= ${reloads} {
		FileAppend("done", Ledger . ".end")
		ExitApp()
	}
	FileAppend("r", Ledger)
	ReloadPreservingSuspend()
}
`;
}

/**
 * The script that presses the key and writes each press and each character it
 * receives, with the system tick. It stops with the driver's last boot.
 * @param {number} reloads How many reloads it lives through.
 * @param {number} every The pause between two presses, in ms.
 * @param {string} held A key held down from the reload's request until the next driver
 *   serves, « sc02a »; "" for none. The modifiers still down after its release are
 *   written on a line « m tick names ».
 * @returns {string}
 */
function typistScript(reloads, every, held) {
	return `\uFEFF#Requires AutoHotkey v2.0+
#SingleInstance Off
; Above the input level of every hotkey of the driver, whose hook then sees the
; presses as it sees a keyboard's.
SendLevel(100)
SetKeyDelay(-1, -1)
ProcessSetPriority("High")
SetTimer(() => (Flush(), ProcessClose(ProcessExist())), -${LIFETIME_MS(reloads)})
Lines := []
Panel := Gui("+AlwaysOnTop")
Field := Panel.AddEdit("w300 h60")
OnMessage(0x102, (Char, *) => Lines.Push("c " . A_TickCount . " " . Char))
; Installed before every driver's, this hook gets each key after theirs: it sees what
; leaves them, whichever window has the focus. Held modifiers are no press.
Seen := InputHook("V L0")
Seen.KeyOpt("{All}", "N")
Seen.KeyOpt("{LShift}{RShift}{LCtrl}{RCtrl}{LAlt}{RAlt}{LWin}{RWin}{CapsLock}", "-N")
Seen.OnKeyDown := (*) => Lines.Push("h " . A_TickCount)
Seen.Start()
Panel.Show()
WinActivate(Panel)
WinWaitActive(Panel, , 5)
Field.Focus()
End := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER") . ".end"
Report := EnvGet("ERGOPTI_RELOAD_BENCH_REPORT")
Ledger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")
Presses := 0, Asked := 0
while !FileExist(End) {
	; The driver's script adds one character for each reload it asks for.
	if FileExist(Ledger) && FileGetSize(Ledger) > Asked {
		Asked := FileGetSize(Ledger)
		Lines.Push("r " . A_TickCount)
		if "${held}" != "" {
			SendEvent("{${held} down}")
			Sleep(${HOLD_MS})
			SendEvent("{${held} up}")
			Sleep(${HOLD_SETTLE_MS})
			Down := ""
			for Name in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"]
				Down .= GetKeyState(Name) ? Name . "," : ""
			Lines.Push("m " . A_TickCount . " " . Down)
		}
	}
	if Lines.Length > 500
		Flush()
	; AutoHotkey asks, after two seconds, whether to go on waiting for the previous
	; driver: nobody serves the keys until someone answers. Any other dialog is
	; named in the report and closed.
	if Dialog := WinExist("ahk_class #32770") {
		Text := RegExReplace(WinGetTitle(Dialog) . " " . WinGetText(Dialog), "\\s+", " ")
		Lines.Push((InStr(Text, "previous instance") ? "d " : "x ") . A_TickCount . " " . Text)
		if InStr(Text, "previous instance")
			ControlClick("Button1", Dialog)
		else
			WinClose(Dialog)
		Sleep(${every})
		continue
	}
	; A window the driver opens takes the focus: those presses reach nobody here.
	if !WinActive(Panel) {
		Lines.Push("b " . A_TickCount)
		WinActivate(Panel)
		Sleep(${every})
		continue
	}
	Lines.Push("p " . A_TickCount)
	SendEvent("{sc010}")
	if !Mod(++Presses, 200)
		Field.Value := ""
	Sleep(${every})
}
Flush()
Flush() {
	global Lines
	Text := ""
	for Line in Lines
		Text .= Line . "\`n"
	Lines := []
	FileAppend(Text, Report, "UTF-8-RAW")
}
ExitApp()
`;
}

/**
 * Reads the typist's report: for each reload, the longest time without a served
 * key, how many presses came out untransformed, how many never came out, and
 * whether AutoHotkey asked about the previous instance.
 * @param {string} report Lines « r tick » (a reload was asked), « p tick » (a
 *   press), « h tick » (a key left the driver's hook), « c tick code » (a character),
 *   « d tick » (AutoHotkey asked whether to keep waiting), « x tick text » (another
 *   dialog), « b tick » (the window had lost the focus).
 * @returns {{unserved_ms: number, raw: number, lost: number, asked: boolean}[]}
 *   A press is lost when neither the hook behind the driver's nor the window saw it:
 *   the first misses keys once Windows drops it, the second when another window has
 *   the focus.
 */
function readGaps(report) {
	const reloads = [];
	// The typist starts before the driver: its first character is the plain one.
	const plain = /^c \d+ (\d+)$/m.exec(report)?.[1];
	let served = 0;
	for (const line of report.split('\n').filter((text) => text.trim())) {
		const [kind, text, code] = line.trim().split(' ');
		const tick = Number(text);
		if (kind === 'r')
			reloads.push({ unserved_ms: 0, raw: 0, asked: false, seen: { p: 0, h: 0, c: 0 } });
		const isServed = kind === 'c' && code !== plain;
		const reload = reloads.at(-1);
		if (reload) {
			if (kind in reload.seen) reload.seen[kind]++;
			reload.raw += Number(kind === 'c' && !isServed);
			reload.asked ||= kind === 'd';
			if (isServed) reload.unserved_ms = Math.max(reload.unserved_ms, tick - served);
		}
		if (isServed) served = tick;
	}
	return reloads.map(({ seen, ...reload }) => ({
		...reload,
		lost: Math.max(0, seen.p - Math.max(seen.h, seen.c))
	}));
}

/**
 * Whether the driver still transformed the key when the typist stopped.
 * @param {string} report As readGaps reads it.
 * @returns {boolean}
 */
function servesAtTheEnd(report) {
	const codes = [...report.matchAll(/^c \d+ (\d+)$/gm)].map((found) => found[1]);
	// The driver ends as the typist does: its very last key may come out plain.
	return codes.slice(-LAST_KEYS).some((code) => code !== codes[0]);
}

/**
 * Splits each reload with the driver's own log: how long the previous driver took
 * to end once asked, and the next one to install its hooks.
 * @param {string} log The driver's log.
 * @returns {{exit_ms: number, boot_ms: number}[]} One per reload.
 */
function readPhases(log) {
	const at = (line) => {
		const [, day, time, ms] = /^\uFEFF?(\S+) (\d\d:\d\d:\d\d):(\d{3})/.exec(line);
		return Date.parse(`${day}T${time}.${ms}Z`);
	};
	const phases = [];
	let asked = null;
	for (const line of log.split(/\r?\n/)) {
		if (/\] Exit requested: reason=(?:Reload|Single)\b/.test(line)) asked = at(line);
		const served = /\] Keys served again .* (\d+) ms after the previous driver ended\.$/.exec(line);
		if (!served || asked === null) continue;
		const boot = Number(served[1]);
		phases.push({ exit_ms: at(line) - boot - asked, boot_ms: boot });
		asked = null;
	}
	return phases;
}

module.exports = { createDriver, parseArgs, readGaps, readPhases, runReloads, servesAtTheEnd };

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
		if (wine) for (const start of WINE_REFUSES) removeStart(code.windows, ...start);
		return { code, fixture };
	} catch (error) {
		code.close();
		throw error;
	}
}

/**
 * What a failed run leaves to read: the driver's last warnings and life-cycle
 * lines, and the dialogs the typist met.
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
	return [...lines.slice(-EVIDENCE_LINES), ...[...dialogs].slice(0, EVIDENCE_LINES)].join('\n');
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
 * Runs the driver through its reloads while the typist presses the key.
 * @param {{reloads: number, every: number, prepared: boolean, wine: boolean, compiled?: boolean, held?: string}} options
 *   What the command line gives, and the key typistScript holds.
 * @param {(windows: string) => void} [alter] Changes the private copy of the driver
 *   before it starts.
 * @returns {Promise<{gaps: object[], phases: object[], log: string, typed: string, served: boolean}>}
 */
async function runReloads(
	{ reloads, every, prepared, wine, compiled = false, held = '' },
	alter = () => {}
) {
	if (!wine && process.platform !== 'win32')
		throw new Error('This benchmark requires Windows, or Wine with --wine.');
	const ahk = process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK;
	if (!fs.existsSync(ahk)) throw new Error('AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.');
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reload-benchmark-'));
	const { code, fixture } = createDriver(scratch, { prepared, wine });
	try {
		alter(code.windows);
		const driver = path.join(code.windows, '.ergopti_reload_benchmark.ahk');
		const typist = path.join(scratch, 'typist.ahk');
		fs.writeFileSync(driver, driverScript(app.ahk, reloads));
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
		start(executable ? { ahk: executable } : { ahk, wrapper: driver });
		await ended(start({ ahk, wrapper: typist }));
		const { logDir } = benchmarkFixturePaths(fixture);
		const log = fs
			.readdirSync(logDir)
			.filter(
				(name) =>
					name.startsWith(AppDirs.data.logs.files.unified_prefix) &&
					!name.startsWith(AppDirs.data.logs.files.errors_prefix)
			)
			.sort()
			.map((name) => fs.readFileSync(path.join(logDir, name), 'utf8'))
			.join('\n');
		const typed = fs.readFileSync(report, 'utf8');
		if (!fs.existsSync(`${ledger}.end`))
			throw new Error(
				`The driver did not complete its reloads before the deadline.\n${evidence(log, typed, logDir)}`
			);
		const gaps = readGaps(typed);
		const phases = readPhases(log);
		if (gaps.length !== reloads || phases.length !== reloads)
			throw new Error(
				`${reloads} reloads left ${gaps.length} gaps and ${phases.length} log pairs.`
			);
		return { gaps, phases, log, typed, served: servesAtTheEnd(typed) };
	} finally {
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

async function main() {
	const options = parseArgs(process.argv.slice(2));
	const { gaps, phases, log } = await runReloads(options);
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
	gaps.forEach((gap, index) => console.log(JSON.stringify({ ...gap, ...phases[index] })));
}

if (require.main === module) {
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}
