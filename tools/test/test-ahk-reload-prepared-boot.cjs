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
 * 1. Two boots: the first, ordinary, writes what a first start writes. Only the
 *    second is judged, as a reload always follows a finished boot.
 * 2. Folders are compared with their modification times, so a file written and
 *    deleted at once is seen too.
 * 3. The same boot then takes over and must end up ready: what waited is started.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { setTimeout } = require('node:timers/promises');
const { spawn, spawnSync } = require('node:child_process');
const { app } = require('../lib/identifiers.cjs');
const { createDriver } = require('../dev/bench-ahk-reload.cjs');
const { interpreterPath, launchCommand } = require('../dev/bench-ahk-keystroke.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('./lib/ahk-startup-fixture.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'a Windows boot that has not taken over yet';
const BOOT_TIMEOUT_MS = 90_000;
// Long enough for the timers the boot armed to run before anything is judged.
const PREPARED_PUMP_MS = 1500;
const POLL_MS = 100;
const SCRIPT = 'ergopti_prepared_boot.ahk';
const TAKE_OVER_FIRST = '\nReloadTakeOver("boot")\n';
const TAKE_OVER_LAST = '\nReloadTakeOver("prepared")\n';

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
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	SetTimer(_PreparedBootTick, 0)
	FileAppend("ready=1\`nicon=" . !A_IconHidden . "\`nlock=" . (_DriverMutexHandle ? 1 : 0) . "\`n",
		EnvGet("ERGOPTI_PREPARED_BOOT_READY"))
	SetTimer(() => ExitApp(), -1000)
}
_PreparedBootReport() {
	Pumped := A_TickCount
	while A_TickCount - Pumped < ${PREPARED_PUMP_MS}
		Sleep(20)
	KeyHistory()
	Seen := RegExMatch(ControlGetText("Edit1", A_ScriptHwnd), "m)^Keybd hook:\\s*(\\w+)", &Hook)
	WinHide(A_ScriptHwnd)
	Children := ""
	for Process in ComObjGet("winmgmts:").ExecQuery("SELECT Name, ParentProcessId FROM Win32_Process")
		if Process.ParentProcessId = ProcessExist()
			Children .= Process.Name . ","
	FileAppend("icon=" . !A_IconHidden . "\`nlock=" . (_DriverMutexHandle ? 1 : 0) . "\`nhook="
		. (Seen ? Hook[1] : "unread") . "\`nchildren=" . Children . "\`nsuspended=" . A_IsSuspended . "\`n",
		EnvGet("ERGOPTI_PREPARED_BOOT_REPORT"))
	Go := EnvGet("ERGOPTI_PREPARED_BOOT_GO")
	while !FileExist(Go)
		Sleep(20)
	Suspend(false)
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
 * @param {string} otherwise What is wrong when it never does.
 */
async function until(holds, otherwise) {
	const deadline = Date.now() + BOOT_TIMEOUT_MS;
	while (!holds()) {
		assert(Date.now() < deadline, otherwise);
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
 * Whether a process of this run is left. A first start reloads once, to load the
 * personal file it has just created, so the child's own end says nothing.
 * @param {string} scratch The folder of this run, in each command line.
 * @returns {boolean}
 */
function driverRuns(scratch) {
	return spawnSync('pgrep', ['-f', `${path.basename(scratch)}.*${SCRIPT}`]).status === 0;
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
 * Holds the take-over back to its last place, where the boot reports first.
 * @param {string} windows The private copy of the driver.
 */
function delayTakeOver(windows) {
	const entry = path.join(windows, app.ahk);
	let source = fs.readFileSync(entry, 'utf8');
	for (const [call, instead] of [
		[TAKE_OVER_FIRST, '\nSuspend(true)\n'],
		[TAKE_OVER_LAST, `\n_PreparedBootReport()${TAKE_OVER_LAST}`]
	]) {
		assert.equal(source.split(call).length, 2, `the entry must hold « ${call.trim()} » once`);
		source = source.replace(call, () => instead);
	}
	fs.writeFileSync(entry, source);
}

async function main() {
	const session = wine.openSession(1);
	const env = { ...process.env, ...session.desktops[0].env };
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-prepared-boot-'));
	const { code, fixture } = createDriver(scratch, true);
	try {
		const script = path.join(code.windows, SCRIPT);
		fs.writeFileSync(script, driverScript());
		const boot = (name) => {
			const folder = path.join(scratch, name);
			fs.mkdirSync(folder);
			const files = Object.fromEntries(
				['ready', 'report', 'go'].map((file) => [file, path.join(folder, file)])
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
		await until(() => !driverRuns(scratch), 'the first driver did not end');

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
			{ icon: '0', lock: '0', hook: 'no', children: '', suspended: '1' },
			'a prepared boot must own nothing that only one driver may own'
		);
		fs.writeFileSync(second.go, '');
		const ready = readFacts(await waitForFile(second.ready));
		assert.deepEqual(ready, { ready: '1', icon: '1', lock: '1' }, 'what waited must be started');
		await until(() => !driverRuns(scratch), 'the second driver did not end');
		assert.equal(
			screenReaderFlag(registry(env)),
			screenReaderFlag(keys),
			'the session must get its screen reader flag back'
		);
		console.log(`[OK] ${LABEL}: it owns nothing, then takes over and is ready.`);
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
