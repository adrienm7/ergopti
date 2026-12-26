// tools/test/test-ahk-reload-prepared-boot.cjs

/**
 * ==============================================================================
 * MODULE: A Windows Boot That Has Not Taken Over Yet
 * DESCRIPTION:
 * Boots the real driver under Wine with its take-over held back until its
 * hotstrings are registered, then looks at what it did meanwhile. A driver that
 * prepares beside the previous one must own nothing yet: no written file or
 * registry value, no keyboard hook, no tray icon, no lock and no child process.
 *
 * FEATURES & RATIONALE:
 * 1. A first, ordinary boot writes what a first start writes. Only the next ones
 *    are judged, as a reload always follows a finished boot.
 * 2. Folders are compared with their modification times, so a file written and
 *    deleted at once is seen too.
 * 3. The same boot then takes over and must end up ready: what waited is started.
 * 4. Each driver is quit once, as the user does, while a save is in progress: nothing
 *    may be left running. A bare ExitApp is refused there, which made this check fail
 *    by chance.
 * 5. Whatever makes a boot write must take over first. Each need is set up in the
 *    real configuration, and the boot must name it before anything changed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { setTimeout } = require('node:timers/promises');
const { spawn, spawnSync } = require('node:child_process');
const { app } = require('../lib/product/identifiers.cjs');
const { createDriver } = require('../dev/ahk/bench-ahk-reload.cjs');
const { interpreterPath, launchCommand } = require('../dev/ahk/bench-ahk-keystroke.cjs');
const { benchmarkFixturePaths } = require('../dev/ahk/bench-ahk-startup.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('./lib/ahk-startup-fixture.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');
const products = require('../lib/product/products.cjs');

const LABEL = 'a Windows boot that has not taken over yet';
const BOOT_TIMEOUT_MS = 90_000;
// Long enough for the timers the boot armed to run before anything is judged.
const PREPARED_PUMP_MS = 1500;
// How long the save lasts that a Quit must wait for.
const SAVING_MS = 500;
const POLL_MS = 100;
const EVIDENCE_LINES = 20;
const SCRIPT = 'ergopti_prepared_boot.ahk';
const TAKE_OVER_MODULE = 'core/lifecycle/engine/reload/take_over.ahk';
const PREPARED = 'everything is prepared';

/**
 * Every file and folder below the roots, with what a write would change.
 * @param {string[]} roots
 * @returns {Map<string, string>}
 */
function snapshot(roots) {
	const seen = new Map();
	const visit = (entry) => {
		const stat = fs.lstatSync(entry, { bigint: true });
		seen.set(entry, `${stat.ino} ${stat.size} ${stat.mtimeNs}`);
		if (stat.isDirectory()) for (const name of fs.readdirSync(entry)) visit(path.join(entry, name));
	};
	roots.forEach(visit);
	return seen;
}

/**
 * The entries that differ between two snapshots.
 * @param {Map<string, string>} before
 * @param {Map<string, string>} after
 * @returns {string[]}
 */
function changes(before, after) {
	return [...new Set([...before.keys(), ...after.keys()])]
		.filter((entry) => before.get(entry) !== after.get(entry))
		.sort();
}

/**
 * The script around the driver: it writes what the prepared boot owns, and ends
 * the driver once it is ready.
 * @returns {string}
 */
function driverScript() {
	return `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_PreparedBootTick, 100)
#Include ${app.ahk}
_PreparedBootTick() {
	; A first start compiles the hotstrings into a cache, which a loaded machine
	; finishes after the driver is ready. The next boot would then have to write it.
	if !(IsSet(_DriverReady) && _DriverReady && _HotstringsCacheIsFresh(_HotstringsCacheTsvPath()))
		return
	SetTimer(_PreparedBootTick, 0)
	FileAppend("ready=1\`nicon=" . !A_IconHidden . "\`nlock=" . (_DriverMutexHandle ? 1 : 0) . "\`n",
		EnvGet("ERGOPTI_PREPARED_BOOT_READY"))
	SetTimer(_PreparedBootQuit, -100)
}
; The user's own Quit, once, while the configuration is being saved: by the first
; start itself, or held open here, so that the moment is no matter of luck.
_PreparedBootQuit() {
	if Token := _ConfigWriteLeaseTryAcquire(ConfigurationFile)
		SetTimer(() => _ConfigWriteLeaseRelease(Token), -${SAVING_MS})
	FileAppend("saving=" . MenuCommandConfigBusy() . "\`n", EnvGet("ERGOPTI_PREPARED_BOOT_QUIT"))
	ActivateExitApp()
}
_PreparedBootReport(Reason) {
	Pumped := A_TickCount
	while Reason == "${PREPARED}" && A_TickCount - Pumped < ${PREPARED_PUMP_MS}
		Sleep(20)
	KeyHistory()
	Seen := RegExMatch(ControlGetText("Edit1", A_ScriptHwnd), "m)^Keybd hook:\\s*(\\w+)", &Hook)
	WinHide(A_ScriptHwnd)
	Children := ""
	for Process in ComObjGet("winmgmts:").ExecQuery("SELECT Name, ParentProcessId FROM Win32_Process")
		if Process.ParentProcessId = ProcessExist()
			Children .= Process.Name . ","
	FileAppend("reason=" . Reason . "\`nicon=" . !A_IconHidden . "\`nlock=" . (_DriverMutexHandle ? 1 : 0) . "\`nhook="
		. (Seen ? Hook[1] : "unread") . "\`nchildren=" . Children . "\`nsuspended=" . A_IsSuspended . "\`n",
		EnvGet("ERGOPTI_PREPARED_BOOT_REPORT"))
	if Reason != "${PREPARED}"
		ProcessClose(ProcessExist())
	Go := EnvGet("ERGOPTI_PREPARED_BOOT_GO")
	while !FileExist(Go)
		Sleep(20)
}
`;
}

/**
 * The user's registry, as Windows would export it.
 * @param {NodeJS.ProcessEnv} env The desktop's environment.
 * @returns {string[]} Its lines.
 */
function registry(env) {
	const run = spawnSync('wine', ['reg', 'export', 'HKCU', 'C:\\registry.reg', '/y'], { env });
	assert.equal(run.status, 0, 'the registry must be readable');
	return fs
		.readFileSync(path.join(env.WINEPREFIX, 'drive_c', 'registry.reg'), 'utf16le')
		.split(/\r?\n/);
}

/**
 * Whether Windows believes a screen reader runs.
 * @param {string[]} keys The user's registry.
 * @returns {string} The value Windows keeps, « "On"="0" » when none does.
 */
function screenReaderFlag(keys) {
	return keys[keys.findIndex((line) => line.endsWith('\\Blind Access]')) + 1];
}

/**
 * Waits until a condition holds.
 * @param {() => boolean} holds
 * @param {string | (() => string)} otherwise What is wrong when it never does.
 */
async function until(holds, otherwise) {
	const deadline = Date.now() + BOOT_TIMEOUT_MS;
	while (!holds()) {
		if (Date.now() >= deadline)
			assert.fail(typeof otherwise === 'function' ? otherwise() : otherwise);
		await setTimeout(POLL_MS);
	}
}

/**
 * Waits for a file the driver writes at once.
 * @param {string} file
 * @returns {Promise<string>} Its text.
 */
async function waitForFile(file) {
	await until(() => fs.existsSync(file), `the driver did not write ${path.basename(file)}`);
	// One more turn lets the writer close it.
	await setTimeout(POLL_MS);
	return fs.readFileSync(file, 'utf8');
}

/**
 * The processes of this run that are left. A first start reloads once, to load the
 * personal file it has just created, so the child's own end says nothing.
 * @param {string} scratch The folder of this run, in each command line.
 * @returns {string} One command line per process.
 */
function driverProcesses(scratch) {
	const run = spawnSync('pgrep', ['-af', `${path.basename(scratch)}.*${SCRIPT}`], {
		encoding: 'utf8'
	});
	if (run.error) throw run.error;
	return run.stdout.trim();
}

/**
 * Waits until the driver and its helpers have ended, and says what holds them otherwise.
 * @param {string} scratch The folder of this run.
 * @param {string} fixture The driver's application-data folder.
 * @param {string} who
 */
async function untilEnded(scratch, fixture, who) {
	await until(
		() => !driverProcesses(scratch),
		() => {
			const { logDir } = benchmarkFixturePaths(fixture);
			const lines = fs
				.readdirSync(logDir)
				.filter((name) => name.endsWith('.log'))
				.flatMap((name) => fs.readFileSync(path.join(logDir, name), 'utf8').split(/\r?\n/))
				.filter((line) => /\[Lifecycle\]|\[ERROR\]/.test(line));
			return [
				`${who} did not end:`,
				driverProcesses(scratch),
				...lines.slice(-EVIDENCE_LINES)
			].join('\n');
		}
	);
}

/**
 * Reads « name=value » lines.
 * @param {string} text
 * @returns {Record<string, string>}
 */
function readFacts(text) {
	return Object.fromEntries(
		text
			.trim()
			.split(/\r?\n/)
			.map((line) => line.split(/=(.*)/).slice(0, 2))
	);
}

/**
 * Holds the take-over back until the boot needs it, where the boot reports first.
 * @param {string} windows The private copy of the driver.
 */
function delayTakeOver(windows) {
	for (const [file, statement, instead] of [
		[app.ahk, '\n\tReloadTakeOver("boot")\n', '\n\tBootHotkeyWindowOpen()\n'],
		[
			TAKE_OVER_MODULE,
			'\tState["reason"] := Reason\n',
			'\tState["reason"] := Reason\n\t_PreparedBootReport(Reason)\n'
		]
	]) {
		const place = path.join(windows, file);
		const source = fs.readFileSync(place, 'utf8');
		assert.equal(
			source.split(statement).length,
			2,
			`${file} must hold « ${statement.trim()} » once`
		);
		fs.writeFileSync(
			place,
			source.replace(statement, () => instead)
		);
	}
}

/**
 * What makes a boot write, or wait for the user: each sets the need up and names the
 * reason the boot must give.
 * @param {string} fixture The driver's application-data folder.
 * @returns {{need: string, arrange: () => void, reason: RegExp}[]}
 */
function needs(fixture) {
	const config = path.join(fixture, 'config');
	const settings = path.join(config, 'autohotkey', 'config.toml');
	const missing = (...names) => fs.rmSync(path.join(config, ...names));
	return [
		{
			need: 'the personal information file is missing',
			arrange: () => missing('personal_info.toml'),
			reason: /^a write to .*\\personal_info\.toml/
		},
		{
			need: 'the personal hotstrings file is missing',
			arrange: () => missing('hotstrings', 'personal_hotstrings.toml'),
			reason: /^a write to .*\\personal_hotstrings\.toml/
		},
		{
			need: 'the personal shortcuts file is missing',
			arrange: () => missing('autohotkey', 'personal_shortcuts.ahk'),
			reason: /^a write to .*\\personal_shortcuts\.ahk/
		},
		{
			need: 'the tap-hold file has an older schema',
			arrange: () =>
				fs.writeFileSync(
					path.join(config, 'autohotkey', 'tap_hold.toml'),
					'[keys.capslock]\ntap = "backspace"\n'
				),
			reason: /^a write to .*\\tap_hold\./
		},
		{
			need: 'the configuration has an older schema',
			arrange: () => {
				const text = fs.readFileSync(settings, 'utf8');
				const [line, version] = /^schema_version = (\d+)$/m.exec(text) || [];
				assert(line, 'the saved configuration must carry its schema');
				fs.writeFileSync(settings, text.replace(line, `schema_version = ${version - 1}`));
			},
			reason: /^a write to .*\\config\./
		},
		{
			need: 'a folder of a former name is left',
			arrange: () => {
				const former = path.join(fixture, products.formerFolders()[0].file_stem);
				fs.mkdirSync(former);
				fs.writeFileSync(path.join(former, 'kept.txt'), 'mine');
			},
			reason: /^a write to .*kept\.txt/
		},
		{
			need: 'there is no configuration yet',
			arrange: () => fs.rmSync(settings),
			reason: /^no configuration yet$/
		}
	];
}

/**
 * Boots once for each need, which the boot must name before anything changed.
 * @param {(name: string) => Record<string, string>} boot Starts a driver, and names its files.
 * @param {string} scratch The folder of this run.
 * @param {string} fixture The driver's application-data folder.
 * @param {string[]} roots What a boot may not change.
 * @returns {Promise<number>} How many needs there are.
 */
async function checkNeeds(boot, scratch, fixture, roots) {
	const saved = path.join(scratch, 'saved');
	fs.cpSync(fixture, saved, { recursive: true, preserveTimestamps: true });
	const all = needs(fixture);
	for (const [index, { need, arrange, reason }] of all.entries()) {
		arrange();
		const untouched = snapshot(roots);
		const { report } = boot(`need-${index}`);
		const early = readFacts(await waitForFile(report));
		assert.match(early.reason, reason, `${need}: the boot must take over for it`);
		assert.deepEqual(changes(untouched, snapshot(roots)), [], `${need}: nothing before that`);
		await untilEnded(scratch, fixture, `${need}: the driver`);
		fs.rmSync(fixture, { recursive: true });
		fs.cpSync(saved, fixture, { recursive: true, preserveTimestamps: true });
	}
	return all.length;
}

async function main() {
	const session = wine.openSession(1);
	const env = { ...process.env, ...session.desktops[0].env };
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-prepared-boot-'));
	const { code, fixture } = createDriver(scratch, { wine: true });
	try {
		const script = path.join(code.windows, SCRIPT);
		fs.writeFileSync(script, driverScript());
		const boot = (name) => {
			const folder = path.join(scratch, name);
			fs.mkdirSync(folder);
			const files = Object.fromEntries(
				['ready', 'report', 'go', 'quit'].map((file) => [file, path.join(folder, file)])
			);
			const variables = { LOCALAPPDATA: interpreterPath(fixture, true) };
			for (const [file, place] of Object.entries(files))
				variables[`ERGOPTI_PREPARED_BOOT_${file.toUpperCase()}`] = interpreterPath(place, true);
			const { command, args } = launchCommand(
				{ ahk: session.ahk, wrapper: script, scratch: folder, wine: true },
				variables
			);
			spawn(command, args, {
				cwd: code.windows,
				env,
				stdio: 'inherit'
			}).on('error', (error) => console.error(error));
			return files;
		};

		const first = boot('first');
		await waitForFile(first.ready);
		assert.deepEqual(
			readFacts(await waitForFile(first.quit)),
			{ saving: '1' },
			'the Quit must meet a save, or this proves nothing'
		);
		await untilEnded(scratch, fixture, 'the first driver');

		delayTakeOver(code.windows);
		const roots = [fixture, code.windows, path.join(env.WINEPREFIX, 'drive_c', 'users')];
		const keys = registry(env);
		const before = snapshot(roots);
		const second = boot('second');
		const prepared = readFacts(await waitForFile(second.report));
		assert.deepEqual(changes(before, snapshot(roots)), [], 'a prepared boot must write nothing');
		assert.deepEqual(registry(env), keys, 'a prepared boot must leave the registry alone');
		assert.deepEqual(
			prepared,
			{ reason: PREPARED, icon: '0', lock: '0', hook: 'no', children: '', suspended: '1' },
			'a prepared boot must own nothing that only one driver may own'
		);
		fs.writeFileSync(second.go, '');
		const ready = readFacts(await waitForFile(second.ready));
		assert.deepEqual(ready, { ready: '1', icon: '1', lock: '1' }, 'what waited must be started');
		await untilEnded(scratch, fixture, 'the second driver');
		assert.equal(
			screenReaderFlag(registry(env)),
			screenReaderFlag(keys),
			'the session must get its screen reader flag back'
		);

		const met = await checkNeeds(boot, scratch, fixture, roots);
		console.log(
			`[OK] ${LABEL}: it owns nothing, takes over before ${met} needs to write, then takes over and is ready.`
		);
	} finally {
		session.dispose();
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this run.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
