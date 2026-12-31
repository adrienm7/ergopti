// tools/test/test-ahk-startup-contract.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Startup Contract
 * DESCRIPTION:
 * Guards the load-order boundary that compilation cannot exercise: globals read
 * by the entry-point auto-execute section must be assigned before that read.
 * Also pins the real-process smoke seam and actionable fatal-startup logging.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const WINDOWS = path.join(ROOT, 'apps', 'ergoptia', 'src', 'windows');
const ENTRY = path.join(WINDOWS, 'Ergoptia.ahk');
const CONFIG_IO = path.join(WINDOWS, 'settings', 'engine', 'io.ahk');
const ERROR_NET = path.join(WINDOWS, 'diagnostics', 'engine', 'reports', 'error_net.ahk');
const LIFECYCLE = path.join(WINDOWS, 'core', 'lifecycle', 'engine', 'lifecycle.ahk');
const SUSPEND_HANDOFF = path.join(
	WINDOWS,
	'core',
	'lifecycle',
	'engine',
	'reload',
	'suspend_handoff.ahk'
);

const errors = [];
const read = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '');
const entry = read(ENTRY);
const configIo = read(CONFIG_IO);
const errorNet = read(ERROR_NET);
const lifecycle = read(LIFECYCLE);
const suspendHandoff = read(SUSPEND_HANDOFF);
const includeNeedle = '#Include settings/engine/io.ahk';
const useNeedle = '_ConfigQueueFullSave(CONFIG_FULL_SAVE_BOOT_DELAY_MS, 0, false)';

if (entry.indexOf(includeNeedle) < 0 || entry.indexOf(includeNeedle) > entry.indexOf(useNeedle)) {
	errors.push(
		'config_io.ahk must execute before the boot full-save API or any of its module globals are read'
	);
}

for (const name of [
	'CONFIG_FULL_SAVE_RETRY_DELAY_MS',
	'CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS',
	'CONFIG_FULL_SAVE_BOOT_DELAY_MS'
]) {
	const assignment = new RegExp(`^global ${name}\\s*:=`, 'gm');
	const owned = (configIo.match(assignment) || []).length;
	if (owned !== 1) errors.push(`${name} must have exactly one assignment in config_io.ahk`);
}

if (!errorNet.includes('Exc.HasProp("Stack") ? " | " . Exc.Stack : ""')) {
	errors.push(
		'fatal startup logs must retain the exception stack (file and line), not only the generic message'
	);
}
if (!entry.includes('ERGOPTI_STARTUP_SMOKE_DIR') || !entry.includes('_DriverStartupSmokeDir')) {
	errors.push('the real entry point must expose the isolated startup-smoke seam');
}
if (!entry.includes('EnsurePersonalShortcutsFile(ScriptInformation["PersonalAhkPath"],')) {
	errors.push(
		'the startup smoke must continue after first-run personal-shortcuts creation instead of escaping through Reload'
	);
}
const smokeReady = entry.indexOf('_DriverBootPhase := "ready"');
const smokeMenuBuild = entry.indexOf('if !BuildTrayMenuDeferred()');
const smokePublicationReceipt = entry.indexOf(
	'StartupSmokeBoot.Inspect(_DriverStartupSmokeInspectShell?)'
);
const smokeExit = entry.indexOf('StartupSmokeBoot.Finish(_DriverStartupSmokeDir', smokeReady);
if (
	smokeReady < 0 ||
	smokeMenuBuild < 0 ||
	smokePublicationReceipt < smokeMenuBuild ||
	smokePublicationReceipt > smokeReady ||
	smokeExit < smokeReady ||
	!entry.includes('throw Error("the configured startup menu could not be published")')
) {
	errors.push(
		'the startup smoke must verify accepted configured-menu publication before input readiness and clean exit'
	);
}
if (
	!lifecycle.includes('BuildTrayMenuDeferred()') ||
	!lifecycle.includes('return false') ||
	!lifecycle.includes('return true')
) {
	errors.push('the deferred tray-menu builder must expose a status the startup smoke can consume');
}

const startupClickOwner = entry.indexOf('global _TrayStartupClick := TrayStartupClick(');
const startupClickOwnerEnd = entry.indexOf('\nif ', startupClickOwner);
if (
	startupClickOwner < 0 ||
	startupClickOwnerEnd < startupClickOwner ||
	entry.slice(startupClickOwner, startupClickOwnerEnd).includes('_TrayStartupCommands.Active')
) {
	errors.push(
		'the first early context request must await the complete root instead of entering a blocking bootstrap menu'
	);
}

const suspendInclude = entry.indexOf('#Include core/lifecycle/engine/reload/suspend_handoff.ahk');
const bootInclude = entry.indexOf('#Include core/lifecycle/engine/boot.ahk');
if (suspendInclude < 0 || bootInclude < 0 || suspendInclude > bootInclude) {
	errors.push('suspend hand-off globals must execute before boot can arm the suspend watchdog');
}
const markerAssignment = /^global SUSPEND_MARKER_FILENAME\s*:=/gm;
if ((suspendHandoff.match(markerAssignment) || []).length !== 1) {
	errors.push('suspend_handoff.ahk must own exactly one SUSPEND_MARKER_FILENAME assignment');
}
if ((lifecycle.match(markerAssignment) || []).length !== 0) {
	errors.push('lifecycle.ahk must not initialize the marker after its boot timer is already armed');
}

// A renamed or moved copy asks the running one to quit (MLC-003). Its wait must
// not swallow keys beside the live owner, a reload successor must never ask the
// instance that started it, and a refusal is logged, then shown.
{
	const code = entry.replace(/^\s*;.*$/gm, '');
	const takeover = code.indexOf('SecondLaunch_TakeOver(');
	const reject = code.indexOf('_DriverMutexDecision != DRIVER_MUTEX_ACQUIRED');
	const exit = code.indexOf('ExitApp(', reject);
	const refusal = code.slice(reject, exit);
	const firstWait = code.indexOf('"WaitForSingleObject"');
	const released = code.indexOf('Suspend(true)', firstWait);
	if (firstWait < 0 || released < firstWait || takeover < released || reject < takeover)
		errors.push(
			'a second launch must release its static hotkeys before it waits for the running copy'
		);
	if (!code.includes('global _DriverOnlyWaits := _ReloadInheritedLaunchTick != ""'))
		errors.push('a reload successor must only wait for the instance that started it');
	if (!/== SECOND_LAUNCH_STILL_OWNED && !_DriverOnlyWaits\)/.test(code.slice(firstWait, takeover)))
		errors.push('only a launch that nothing watches may ask the running copy to quit');
	const logged = refusal.indexOf('LoggerAppendBootstrapLine(');
	const shown = refusal.indexOf('SecondLaunch_ShowRefusal(');
	if (logged < 0 || shown < logged)
		errors.push('a refused second launch must log its reason, then show it to the user');
	// The instance a reload came from has closed its window by then: nobody else is
	// left to serve the keys or to report anything (reload-leaves-no-driver).
	if (
		!/== SECOND_LAUNCH_STILL_OWNED && _DriverAfterReload\)[^]*?SecondLaunch_AwaitExit\(/.test(
			code.slice(takeover, reject)
		)
	)
		errors.push('a reload successor must wait for the whole exit of the previous instance');
	if (!/if \(\(!_DriverOnlyWaits \|\| _DriverAfterReload\) &&/.test(refusal))
		errors.push('a reload that leaves no driver must be shown to the user');
	if (
		!/if SecondLaunch_ShowRefusal\([^{}]*, _DriverAfterReload\)\s*SecondLaunch_Relaunch\(\)/.test(
			refusal
		)
	)
		errors.push('a reload that leaves no driver must offer another try');
}

if (errors.length) {
	console.error('\x1b[31m[ERROR] AHK startup contract:\x1b[0m');
	for (const error of errors) console.error(`    - ${error}`);
	process.exit(1);
}

console.log(
	'\x1b[32m[OK] AHK startup contract: early globals, fatal diagnostics, and smoke seam are wired.\x1b[0m'
);
