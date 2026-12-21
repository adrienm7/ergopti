// tools/test/test-keyboard-hook-guard-contract.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Hook Guard Source Contract
 * DESCRIPTION:
 * Windows removes a low-level keyboard hook whose callback overruns
 * LowLevelHooksTimeout and tells the process nothing. The Windows driver
 * reinstalls the hook periodically (InstallKeybdHook(true, true)) while idle.
 * AutoHotkey does not run in CI containers without Windows, so this gate pins
 * what the AHK suite (tests/unit/platform/input/test_keyboard_hook_guard.ahk)
 * proves on a Windows runner: the two timings live once in the shared registry,
 * the guard reads them from it, the reinstall is forced, a held key or an input
 * transaction skips it, and boot and shutdown own the lifecycle.
 *
 * ROOT CAUSE ENCODED:
 * The reinstall rebuilds the hook's key state. Run under a held key it would
 * leave the application seeing the key down and the hook seeing it up. The
 * guard therefore reinstalls only when the physical input is idle (a held key
 * repeats, which resets the clock), the driver holds no key synthetically and
 * no input transaction is in flight. It does not poll the key state: that adds
 * a call to the compiled script's antivirus surface (tools/ci/windows-exe-av-surface.json).
 *
 * FEATURES & RATIONALE:
 * 1. Each assertion reads the production source, comments stripped, so prose
 *    cannot satisfy it; a renamed owner fails instead of passing silently.
 * 2. The cadence is a registry integer pair, never a driver literal.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'apps', 'ergoptia');
const WIN = path.join(SP, 'windows');

const errors = [];

function read(file) {
	return fs.readFileSync(file, 'utf8').replace(/^﻿/, '');
}

function stripAhkComments(src) {
	return src
		.replace(/\/\*[\s\S]*?\*\//g, '')
		.split('\n')
		.map((line) => line.replace(/^\s*;.*$/, ''))
		.join('\n');
}

function check(condition, message) {
	if (!condition) errors.push(message);
}

const registry = toml.parse(read(path.join(SP, '_shared/core/timing/data/constants.toml')));
const interval = registry.adapters.keyboard_hook_reinstall_interval_ms;
const idle = registry.adapters.keyboard_hook_reinstall_idle_ms;
check(
	Number.isInteger(interval) && interval >= 10000,
	'interval must be an integer of at least 10 s'
);
check(
	Number.isInteger(idle) && idle >= 1000,
	'idle requirement must be an integer of at least 1 s'
);
check(interval > idle, 'the interval must exceed the idle requirement');

const guardPath = path.join(WIN, 'platform/input/keyboard_hook_guard.ahk');
const guard = stripAhkComments(read(guardPath));
check(
	/TimingsGet\("adapters",\s*"keyboard_hook_reinstall_interval_ms"\)/.test(guard),
	'the guard must read its interval from the registry'
);
check(
	/TimingsGet\("adapters",\s*"keyboard_hook_reinstall_idle_ms"\)/.test(guard),
	'the guard must read its idle requirement from the registry'
);
check(
	/InstallKeybdHook\(true,\s*true\)/.test(guard),
	'the reinstall must force the hook (ForceReload true)'
);
check(
	!/GetAsyncKeyState|GetKeyState|GetKeyboardState/.test(guard),
	'the guard must not poll the key state (the antivirus surface ceiling): the idle clock and the driver ledgers say it is idle'
);
check(
	/_TH_SyntheticHeldKeys/.test(guard) && /_GK_Held/.test(guard),
	'the guard must treat a synthetic hold (tap-hold, game key) as busy'
);
check(
	/Port\["idle"\]\.Call\(\)\s*<\s*IdleRequiredMs/.test(guard) &&
		/Port\["busy"\]\.Call\(\)/.test(guard),
	'a recent physical input or an input transaction must skip the reinstall'
);
check(
	/LoggerStart\("KeyboardHookGuard"/.test(guard) &&
		/LoggerSuccess\("KeyboardHookGuard"/.test(guard),
	'the guard must log its lifecycle with the central logger'
);
check(/TimerSetCallback/.test(guard), 'the guard must schedule through the owned timer wrapper');

// The stall watchdog: its period and the timeout bounds are registry integers,
// the timeout is read from the registry value Windows applies, and a stall is a
// [HotPath] line naming the profiler's culprit.
const watch = registry.adapters.keyboard_hook_watchdog_interval_ms;
const timeoutDefault = registry.adapters.keyboard_hook_timeout_default_ms;
const timeoutMax = registry.adapters.keyboard_hook_timeout_max_ms;
check(
	Number.isInteger(watch) && watch > 0 && watch < timeoutDefault,
	'the watchdog period must be a positive integer below the default hook timeout'
);
check(
	Number.isInteger(timeoutDefault) && Number.isInteger(timeoutMax) && timeoutDefault <= timeoutMax,
	'the hook timeout default must be an integer no larger than its cap'
);
for (const key of [
	'keyboard_hook_watchdog_interval_ms',
	'keyboard_hook_timeout_default_ms',
	'keyboard_hook_timeout_max_ms'
]) {
	check(
		guard.includes(`TimingsGet("adapters", "${key}")`),
		`the guard must read ${key} from the registry`
	);
}
check(
	/RegRead\("HKCU\\Control Panel\\Desktop",\s*"LowLevelHooksTimeout"/.test(guard),
	'the watchdog must read LowLevelHooksTimeout from the registry'
);
check(
	/LoggerError\("HotPath"/.test(guard) && /HotPath_TakeStallCulprit/.test(guard),
	'a stall must be a [HotPath] line naming the profiler culprit'
);

// (menu-stall-2026-12-21) A submenu built before paint holds the native menu's
// loop: a 553-653 ms hold, past LowLevelHooksTimeout, fell inside the menu
// while the Hotstrings submenu was built. The renderer
// serves the hook between its rows with a peek that delivers sent messages
// only, so no posted message, hotkey or timer runs inside a build.
const serve = registry.adapters.keyboard_hook_serve_interval_ms;
check(
	Number.isInteger(serve) && serve > 0 && serve * 3 < timeoutDefault,
	'the hook serve interval must be a positive integer far below the default hook timeout'
);
check(
	guard.includes('TimingsGet("adapters", "keyboard_hook_serve_interval_ms")'),
	'the guard must read keyboard_hook_serve_interval_ms from the registry'
);
check(
	/DllCall\("User32\\PeekMessageW",[^\n]*PM_QS_SENDMESSAGE/.test(guard) &&
		/PM_QS_SENDMESSAGE := 0x400000\b/.test(guard),
	'the hook serve must peek sent messages only (PM_QS_SENDMESSAGE, PM_NOREMOVE)'
);
const renderer = stripAhkComments(read(path.join(WIN, 'menu/engine/manifest_menu.ahk')));
for (const owner of ['MenuRenderer_Build', '_MR_RenderRows']) {
	const start = renderer.search(new RegExp(`^${owner}\\(`, 'm'));
	const bodyStart = start < 0 ? -1 : renderer.indexOf('\n', start) + 1;
	const next =
		bodyStart <= 0
			? -1
			: renderer.slice(bodyStart).search(/^[A-Za-z_][A-Za-z0-9_]*\(.*\)\s*\{\s*$/m);
	const body = bodyStart <= 0 ? '' : renderer.slice(start, next < 0 ? undefined : bodyStart + next);
	check(
		/BetweenRows := MenuRenderer_BetweenRows\(\)/.test(body) &&
			/for (Item in MenuDef|Row in Rows) \{\s*(?:if ProbeToken\s*MenuDeferred_ProbeStep\([^\n]*\)\s*)?if BetweenRows\s*BetweenRows\.Call\(\)/.test(
				body
			),
		`${owner} must make its between-rows call at the top of its row loop`
	);
}
check(
	/^KeyboardHookGuard_Start\(\)\s*MenuRenderer_BetweenRows\(KeyboardHookGuard_ServeHook\)/m.test(
		stripAhkComments(read(path.join(WIN, 'Ergoptia.ahk')))
	),
	'boot must install the hook serve between menu rows once the guard runs'
);

const entry = stripAhkComments(read(path.join(WIN, 'Ergoptia.ahk')));
check(/^KeyboardHookGuard_Start\(\)/m.test(entry), 'boot must start the guard');
check(
	/#Include platform\/input\/keyboard_hook_guard\.ahk/.test(entry),
	'the entry must include the guard module'
);
const lifecycle = stripAhkComments(read(path.join(WIN, 'core/lifecycle/engine/lifecycle.ahk')));
check(/KeyboardHookGuard_Stop\(\)/.test(lifecycle), 'shutdown must stop the guard');
const runAll = read(path.join(WIN, 'tests/run_all.ahk'));
check(
	/#Include unit\/platform\/input\/test_keyboard_hook_guard\.ahk/.test(runAll) &&
		/#Include \.\.\/platform\/input\/keyboard_hook_guard\.ahk/.test(runAll),
	'run_all.ahk must include the module and its test'
);

// The stall report and the UIA poll's spawn rule are structural facts of the
// whole driver: a scan of every window event procedure and of the poll's body,
// pinned here rather than by AHK tests that read the driver's source.
function driverFiles(directory) {
	const files = [];
	for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
		const full = path.join(directory, entry.name);
		if (entry.isDirectory()) {
			if (full !== path.join(WIN, 'tests')) files.push(...driverFiles(full));
		} else if (entry.name.toLowerCase().endsWith('.ahk')) files.push(full);
	}
	return files;
}
const driver = driverFiles(WIN)
	.map((file) => stripAhkComments(read(file)))
	.join('\n');
/** The braced body of a top-level function definition, or '' when none. */
function funcBody(name) {
	const head = new RegExp(`^[ \\t]*${name}\\([^)\\n]*\\)\\s*\\{`, 'm').exec(driver);
	if (!head) return '';
	let depth = 0;
	for (let i = head.index + head[0].length - 1; i < driver.length; i++) {
		const c = driver[i];
		if (c === '"' || c === "'") {
			const end = driver.indexOf(c, i + 1);
			const eol = driver.indexOf('\n', i + 1);
			if (end !== -1 && (eol === -1 || end < eol)) i = end;
			continue;
		}
		if (c === '{') depth++;
		else if (c === '}' && --depth === 0) return driver.slice(head.index, i + 1);
	}
	return '';
}
// (stall-attribution-2026-12-17) A WinEventProc takes seven parameters: every
// CallbackCreate of seven is one, and each counts itself so a backlog shows.
const winEventProcs = new Set();
for (const m of driver.matchAll(/CallbackCreate\(\s*(\w+)\s*,\s*("[^"]*")?\s*,\s*7\s*\)/g))
	winEventProcs.add(m[1]);
check(
	winEventProcs.size >= 5,
	`the scan must find the driver's window event procedures (found ${winEventProcs.size})`
);
for (const proc of winEventProcs) {
	const body = funcBody(proc);
	check(
		body.includes('HotPath_NoteWinEvent()'),
		`${proc} is a window event procedure: it must count itself for the stall report`
	);
}
// (uia-spawn-quiet, field log 2026-12-17) Creating the UIA worker inline held
// the hook's thread 655 ms: the poll skips a tick whose worker is not ready and
// asks the quiet admission before its own segment opens.
const poll = funcBody('_UIA_SelectionPollTick');
check(poll !== '', '_UIA_SelectionPollTick() must exist in the driver source');
check(!/UIASW_Start\(/.test(poll), 'the selection poll must not create the worker inline');
const readyPos = poll.indexOf('if !UIASW_IsReady() {');
const quietPos = poll.indexOf('UIASW_StartWhenQuiet()');
const segmentPos = poll.indexOf('_HpPoll := HotPath_Now()');
check(
	readyPos >= 0 && quietPos > readyPos && segmentPos > quietPos,
	'a worker that is not ready must skip the tick through UIASW_StartWhenQuiet before the UIA.SelectionPoll segment opens'
);
for (const caller of ['UIASW_WarmStart', '_HsTplSourceUrl']) {
	const body = funcBody(caller);
	check(
		!/UIASW_Start\(/.test(body),
		`${caller} must start the worker through UIASW_StartWhenQuiet, which keeps the memory gate`
	);
}
check(
	funcBody('UIASW_StartWhenQuiet').includes('HotPath_LogIfSlow("UIA.WorkerSpawn"'),
	'the spawn is timed under its own segment so a stall it causes names it'
);

for (const file of [
	guardPath,
	path.join(WIN, 'tests/unit/platform/input/test_keyboard_hook_guard.ahk')
]) {
	const bytes = fs.readFileSync(file);
	check(
		bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf,
		`${path.relative(ROOT, file)} must keep its UTF-8 BOM`
	);
	check(!bytes.includes(0x0d), `${path.relative(ROOT, file)} must use LF`);
}

if (errors.length) {
	console.error(errors.map((e) => `not ok - ${e}`).join('\n'));
	process.exit(1);
}
console.log('ok - keyboard hook guard source contract');
