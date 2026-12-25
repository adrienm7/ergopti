// tools/test/lib/wine-boot.cjs

/**
 * ==============================================================================
 * MODULE: Start of the Windows Driver under Wine
 * DESCRIPTION:
 * Boots the real Windows driver to ready on a Linux host, from a private copy of
 * its sources and a private configuration, and names what went wrong.
 *
 * FEATURES & RATIONALE:
 * 1. Loading a script does not run it: a global read before its module is
 *    loaded, a menu that throws or an error logged while starting showed only in
 *    the Windows CI, where test-ahk-full-startup-smoke.cjs boots every user state.
 * 2. Three states here: no configuration, the defaults the wizard writes, and the
 *    AI switched off, whose second boot loads another include graph.
 * 3. A boot is judged as on Windows: it publishes its receipt, exits 0 and logs no
 *    error, but for the ones KNOWN names, which only say what Wine lacks.
 * 4. A window nobody closes holds the boot: it is stopped after a minute, and the
 *    end of its log says where it stood.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude
} = require('./ahk-startup-fixture.cjs');
const AppDirs = require('./app-dirs.cjs');
const wine = require('./wine-host.cjs');

const BOOT_TIMEOUT_MS = 60000;
const NONCE = 'b'.repeat(32);
const WRAPPER = '.ergopti_startup_wine.ahk';
const SHOWN_LINES = 12;
// Every Windows 10 and 11 has PowerShell 5.1, and the driver reads its version
// here; without it a warning window waits for a click.
const POWERSHELL = [
	'HKLM\\SOFTWARE\\Microsoft\\PowerShell\\3\\PowerShellEngine',
	'/v',
	'PowerShellVersion',
	'/d',
	'5.1.19041.1'
];
// What a boot with the AI off writes, which the next one includes.
const AI_OFF_GRAPH = ['_generated', 'ai_off', 'ai', 'graph.ahk'];
// What the driver logs because Wine is not Windows, each with what is missing.
const KNOWN = [
	// The undocumented dark menus of uxtheme.dll.
	/\[TrayMenuStyle\] uxtheme exports no ordinal \d+ or \d+; the menus stay light\./,
	/\[ErrorDialog\] Startup smoke run: the error window for 'TrayMenuStyle' is not opened\./
];

/**
 * The script that starts the driver. An uncaught error ends the boot with its text:
 * its window would hold it, and an early one comes before the log exists. The AI-off
 * graph is written as soon as the driver is ready, not at its idle moment, whose
 * timer is stopped first: fired in the middle, it took the file being written.
 */
const wrapperOf = (entry) => `\uFEFF#Requires AutoHotkey v2.0+
OnError(_WineBoot_End)
_DriverStartupSmokeInspect := _WineBoot_Ready
#Include ${entry}

_WineBoot_End(Thrown, *) {
	FileAppend(Thrown.Message . " (" . Thrown.Extra . ")\`n" . Thrown.Stack, "*", "UTF-8")
	DllCall("ExitProcess", "UInt", 3)
}

_WineBoot_Ready(*) {
	SetTimer(_AiOffVariant_RefreshTimer, 0)
	AiOffVariant_Refresh()
}
`;

/** The states to boot, by the text of their config.toml; twice for another graph. */
const states = (driver) => [
	{ name: 'no configuration', config: null, boots: 1 },
	{
		name: 'the default configuration',
		config: fs.readFileSync(path.join(driver, '_generated', 'config_template.toml'), 'utf8'),
		boots: 1
	},
	{ name: 'the AI off', config: '[llm]\nenabled = false\nagent_mode = "off"\n', boots: 2 }
];

/**
 * The errors a boot logged that Wine does not explain.
 * @param {string} log Text of its main logs.
 * @returns {string[]}
 */
const foreignErrors = (log) =>
	log
		.split(/\r?\n/)
		.filter((line) => /\[(?:ERROR|FATAL)\]/.test(line) || line.includes('the error window for'))
		.filter((line) => !KNOWN.some((known) => known.test(line)));

/** The text of the main logs below a boot's folder. */
function logOf(root) {
	const logs = path.join(root, ...AppDirs.segments('logs.windows', 'windows'));
	if (!fs.existsSync(logs)) return '';
	return fs
		.readdirSync(logs)
		.filter((name) => name.endsWith('.log') && !name.includes('errors_'))
		.map((name) => fs.readFileSync(path.join(logs, name), 'utf8'))
		.join('\n');
}

/**
 * What went wrong in a boot that ended, or null.
 * @param {{status: number|null, stopped: string|null, output: string}} result
 * @param {boolean} isReady Whether it published its receipt.
 * @param {string} log Text of its main logs.
 * @returns {string|null}
 */
function bootProblem(result, isReady, log) {
	const errors = foreignErrors(log);
	const tail = () => log.trim().split(/\r?\n/).slice(-SHOWN_LINES).join('\n');
	if (result.stopped)
		return `it did not end in ${BOOT_TIMEOUT_MS / 1000} s, maybe behind a window:\n${tail()}`;
	if (result.status !== 0) return `it exited ${result.status}.\n${result.output.trim()}\n${tail()}`;
	if (!isReady) return `it ended without its ready receipt:\n${tail()}`;
	if (errors.length === 0) return null;
	return `it logged ${errors.length} error(s):\n${errors.slice(0, SHOWN_LINES).join('\n')}`;
}

/**
 * Boots one state of the driver on one desktop.
 * @param {object} desktop Desktop of an open wine-host session.
 * @param {{driver: string, folder: string, state: object, run: Function}} boot
 *   folder is a private one; run(args, options) runs AutoHotkey on the desktop.
 * @returns {Promise<string|null>} The problem, or null.
 */
async function bootState({ driver, folder, state, run }) {
	const root = path.join(folder, 'data');
	const settings = path.join(root, 'config', 'autohotkey');
	fs.mkdirSync(settings, { recursive: true });
	if (state.config !== null) fs.writeFileSync(path.join(settings, 'config.toml'), state.config);
	const code = createStartupCodeFixture(path.join(folder, 'code'), driver, { ownShared: true });
	try {
		const entry = `${require('#products').name('app', 'file_stem')}.ahk`;
		fs.writeFileSync(path.join(code.windows, WRAPPER), wrapperOf(entry));
		prepareStartupPersonalInclude(code.windows, wine.windowsPath(path.join(root, 'config')));
		const receipt = path.join(root, 'ready.json');
		for (let boot = 1; boot <= state.boots; boot += 1) {
			fs.rmSync(receipt, { force: true });
			const result = await run([WRAPPER], {
				cwd: code.windows,
				env: {
					LOCALAPPDATA: wine.windowsPath(root),
					ERGOPTI_STARTUP_SMOKE_DIR: wine.windowsPath(root),
					ERGOPTI_STARTUP_SMOKE_NONCE: NONCE
				},
				stallMs: BOOT_TIMEOUT_MS
			});
			const problem = bootProblem(result, fs.existsSync(receipt), logOf(root));
			if (problem) return boot === 1 ? problem : `boot ${boot}: ${problem}`;
			// Without it the next boot would load the same graph and prove nothing.
			if (boot < state.boots && !fs.existsSync(path.join(code.windows, ...AI_OFF_GRAPH)))
				return 'its first boot did not prepare the graph without the AI';
		}
		return null;
	} finally {
		code.close();
	}
}

/**
 * Boots every state over the desktops of a session.
 * @param {object} session Open wine-host session.
 * @param {string} driver The checkout's windows/ folder.
 * @param {(desktop: object, args: string[], options: object) => Promise<object>} runOn
 * @returns {Promise<{file: string, output: string}[]>} The states that did not start.
 */
async function bootDriver(session, driver, runOn) {
	const queue = states(driver);
	const failures = [];
	await Promise.all(
		session.desktops.map(async (desktop) => {
			if (queue.length > 0) wine.addRegistryValue(desktop, POWERSHELL);
			for (let state = queue.shift(); state; state = queue.shift()) {
				const started = Date.now();
				const folder = fs.mkdtempSync(path.join(session.root, 'boot-'));
				const run = (args, options) => runOn(desktop, args, options);
				const problem = await bootState({ driver, folder, state, run });
				fs.rmSync(folder, { recursive: true, force: true });
				const seconds = ((Date.now() - started) / 1000).toFixed(1);
				console.log(
					`  ${problem ? 'DOES NOT START' : 'starts'}: the driver with ${state.name} (${seconds} s)`
				);
				if (problem) failures.push({ file: `the driver with ${state.name}`, output: problem });
			}
		})
	);
	return failures;
}

module.exports = { bootDriver, bootProblem, foreignErrors };
