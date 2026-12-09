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
const SP = path.join(ROOT, 'static', 'ergopti_plus');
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

const entry = stripAhkComments(read(path.join(WIN, 'ErgoptiPlus.ahk')));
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
