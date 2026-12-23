// tools/dev/try-ahk-exit-while-opening.cjs

/**
 * ==============================================================================
 * MODULE: Exit While A WebView2 Window Opens
 * DESCRIPTION:
 * Boots the real Windows driver in a private copy, opens one of its WebView2
 * windows and ends the driver a moment later, at several moments of the opening.
 * Fails when Windows recorded a crash of the interpreter meanwhile.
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
const { app } = require('../lib/identifiers.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('../test/lib/ahk-startup-fixture.cjs');
const { DEFAULT_AHK } = require('./bench-ahk-keystroke.cjs');
const { createDriver } = require('./bench-ahk-reload.cjs');

// From the window's first frame to a controller that is ready, on a cold machine.
const DELAYS_MS = [20, 60, 120, 250, 500, 1000];
const RUN_TIMEOUT_MS = 60_000;
const POLL_MS = 200;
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
	; The browser warm-up has its own retirement: this is about every other window.
	WebView_StopBrowserWarmup()
	SetTimer(() => (FileAppend("exit", EnvGet("ERGOPTI_EXIT_WHILE_OPENING")), ExitApp()), -${delay})
	_PathsEdWeb_TryOpen()
}
`;
}

/**
 * The crashes of the interpreter Windows recorded since a moment.
 * @param {Date} since
 * @returns {string[]} One line per crash.
 */
function crashes(since) {
	const query =
		`Get-WinEvent -FilterHashtable @{LogName='Application';ProviderName='Application Error';` +
		`StartTime=[datetime]'${since.toISOString()}'} -ErrorAction SilentlyContinue | ` +
		`Where-Object { $_.Message -match 'AutoHotkey' } | ` +
		`ForEach-Object { ($_.Message -replace '\\s+', ' ').Substring(0, 200) }`;
	const run = spawnSync('powershell', ['-NoProfile', '-Command', query], { encoding: 'utf8' });
	if (run.error) throw run.error;
	return run.stdout.split(/\r?\n/).filter(Boolean);
}

async function main() {
	if (process.platform !== 'win32') throw new Error('Only Windows has WebView2.');
	const ahk = process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK;
	let failed = 0;
	for (const delay of DELAYS_MS) {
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
				stdio: 'inherit'
			}).on('error', (error) => console.error(error));
			const deadline = Date.now() + RUN_TIMEOUT_MS;
			while (!fs.existsSync(done)) {
				if (Date.now() > deadline) throw new Error(`${delay} ms: the driver did not end.`);
				await setTimeout(POLL_MS);
			}
			await setTimeout(REPORT_MS);
			const seen = crashes(since);
			if (seen.length > 0) failed++;
			console.log(
				`exit ${delay} ms after the opening: ${seen.length ? seen.join(' | ') : 'clean'}`
			);
		} finally {
			code.close();
			// Delete only the exact fresh mkdtemp tree owned by this run.
			await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
		}
	}
	if (failed > 0) throw new Error(`The driver crashed as it exited in ${failed} run(s).`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
