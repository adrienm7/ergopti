// tools/dev/ahk/try-ahk-exit-while-opening.cjs

/**
 * ==============================================================================
 * MODULE: Exit While A WebView2 Window Opens
 * DESCRIPTION:
 * Boots the real Windows driver in a private copy, opens one of its WebView2
 * windows and ends the driver a moment later, at several moments of the opening.
 * Fails when the driver still runs afterwards, or when Windows recorded a crash.
 *
 * FEATURES & RATIONALE:
 * 1. A controller still being created when the script's objects are gone calls into
 *    freed memory, and Windows then holds the process for its error report. Wine has
 *    no WebView2, so only Windows can show it.
 * 2. Windows' own event log is the witness: a crash during the exit reaches neither
 *    the driver's log nor, after a reload, the exit code of the process we started.
 *
 * Usage: node try-ahk-exit-while-opening.cjs
 *   Quit the installed driver first. ERGOPTI_AHK_EXE names AutoHotkey64.exe when it is
 *   not installed by default.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { setTimeout } = require('node:timers/promises');
const { app } = require('../../lib/product/identifiers.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('../../test/lib/ahk-startup-fixture.cjs');
const { DEFAULT_AHK } = require('./bench-ahk-keystroke.cjs');
const { createDriver } = require('./bench-ahk-reload.cjs');
const { benchmarkFixturePaths } = require('./bench-ahk-startup.cjs');

// From the window's first frame to a controller that is ready, on a cold machine; dense
// where a crash was seen: 60 ms in, on one machine of four.
const DELAYS_MS = [10, 20, 30, 40, 50, 60, 70, 80, 100, 120, 250, 500, 1000];
const SETTLE_MS = 5000;
const RUN_TIMEOUT_MS = 60_000;
const POLL_MS = 200;
const EVIDENCE_LINES = 45;
// Windows writes the event once its error report is made.
const REPORT_MS = 8000;

/**
 * The script that opens a window and ends the driver.
 * @param {number} delay How long after the opening began, in ms.
 * @returns {string}
 */
function driverScript(delay) {
	return `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_ExitWhileOpeningTick, 50)
#Include ${app.ahk}
_ExitWhileOpeningTick() {
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	SetTimer(_ExitWhileOpeningTick, 0)
	; The boot's own saves refuse an exit, and its browser warm-up has its own retirement.
	SetTimer(_ExitWhileOpeningGo, -${SETTLE_MS})
}
_ExitWhileOpeningGo() {
	SetTimer(() => (FileAppend("exit", EnvGet("ERGOPTI_EXIT_WHILE_OPENING")), ExitApp()), -${delay})
	_PathsEdWeb_TryOpen()
}
`;
}

/**
 * Runs a PowerShell command.
 * @param {string} command
 * @returns {string[]} Its non-empty output lines.
 */
function powershell(command) {
	const run = spawnSync('powershell', ['-NoProfile', '-NonInteractive', '-Command', command], {
		encoding: 'utf8',
		timeout: RUN_TIMEOUT_MS
	});
	if (run.error) throw run.error;
	return run.stdout.split(/\r?\n/).filter(Boolean);
}

/**
 * The crashes of the interpreter Windows recorded since a moment.
 * @param {Date} since
 * @returns {string[]} One line per crash.
 */
function crashes(since) {
	return powershell(
		`Get-WinEvent -FilterHashtable @{LogName='Application';ProviderName='Application Error';` +
			`StartTime=[datetime]'${since.toISOString()}'} -ErrorAction SilentlyContinue | ` +
			`Where-Object { $_.Message -match 'AutoHotkey' } | ` +
			`ForEach-Object { ($_.Message -replace '\\s+', ' ').Substring(0, 200) }`
	);
}

/**
 * The processes started from a folder: a first start reloads once, so the driver to
 * watch is not always the process we started.
 * @param {string} folder
 * @param {string} [action] What to do with each, a PowerShell pipeline stage.
 * @returns {string[]} Their ids.
 */
function processesOf(folder, action = '') {
	return powershell(
		`Get-CimInstance Win32_Process -Filter "Name like 'AutoHotkey%'" | ` +
			`Where-Object { $_.CommandLine -like '*${path.basename(folder)}*' } | ` +
			`ForEach-Object { $_.ProcessId${action} }`
	);
}

/**
 * The driver's last lines.
 * @param {string} fixture Its application-data folder.
 * @returns {string}
 */
function lastLines(fixture) {
	const { logDir } = benchmarkFixturePaths(fixture);
	if (!fs.existsSync(logDir)) return 'no log';
	return fs
		.readdirSync(logDir)
		.filter((name) => name.endsWith('.log'))
		.map((name) => fs.readFileSync(path.join(logDir, name), 'utf8'))
		.join('\n')
		.split(/\r?\n/)
		.slice(-EVIDENCE_LINES)
		.join('\n');
}

/**
 * Opens the window and ends the driver once.
 * @param {string} ahk The interpreter.
 * @param {number} delay How long after the opening began, in ms.
 * @returns {Promise<string>} What went wrong, "" when the driver ended cleanly.
 */
async function tryOnce(ahk, delay) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-exit-while-opening-'));
	const { code, fixture } = createDriver(scratch, { wine: false });
	try {
		const script = path.join(code.windows, '.ergopti_exit_while_opening.ahk');
		const done = path.join(scratch, 'done');
		fs.writeFileSync(script, driverScript(delay));
		const since = new Date();
		spawn(ahk, ['/ErrorStdOut', script], {
			cwd: code.windows,
			env: { ...process.env, LOCALAPPDATA: fixture, ERGOPTI_EXIT_WHILE_OPENING: done },
			stdio: 'ignore'
		}).unref();
		const deadline = Date.now() + RUN_TIMEOUT_MS;
		while (!fs.existsSync(done)) {
			if (Date.now() > deadline) return `the driver never asked to end\n${lastLines(fixture)}`;
			await setTimeout(POLL_MS);
		}
		await setTimeout(REPORT_MS);
		if (processesOf(scratch).length > 0) return `the driver still runs\n${lastLines(fixture)}`;
		return crashes(since).join(' | ');
	} finally {
		processesOf(scratch, '; Stop-Process -Id $_.ProcessId -Force');
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this run.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

async function main() {
	if (process.platform !== 'win32') throw new Error('Only Windows has WebView2.');
	let failed = 0;
	for (const delay of DELAYS_MS) {
		const wrong = await tryOnce(process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK, delay);
		console.log(`exit ${delay} ms after the opening: ${wrong || 'clean'}`);
		if (wrong) failed++;
	}
	if (failed > 0) throw new Error(`The driver did not end cleanly in ${failed} run(s).`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
