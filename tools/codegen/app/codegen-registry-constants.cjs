// tools/codegen/app/codegen-registry-constants.cjs

/**
 * ==============================================================================
 * MODULE: Timing Registry Constants Codegen
 * DESCRIPTION:
 * Projects common/core/timing/data/constants.toml onto the readers that cannot
 * parse it at runtime: macos/_generated/registry_limits.lua, the [limits] byte
 * caps for the macOS modules loaded before infra.timings exists,
 * windows/_generated/registry_limits.ahk, the same caps for the Windows code
 * that runs before TimingsLoadShared() (the detached keystats worker) plus the
 * few other keys a Windows global or class static initializer reads, and
 * LauncherTimings.generated.swift, the [launcher] durations of the Swift
 * launcher's sleeps and polls plus its shared LLM route-probe budget and the
 * quit deadline, and linux/_generated/launch_timings.sh, the bound a second
 * Linux launch waits for the running daemon's controlled exit.
 *
 * WHY THIS EXISTS:
 * infra.timings parses the registry through the TOML reader, whose cache
 * provider is adapters.toml_cache, and reports the load through infra.logger,
 * whose transport is adapters.log_transport. Those modules, and
 * adapters.shell_runner on the same early boot path, therefore kept typed
 * copies of their byte caps: a runtime read sits beneath its own reader, and a
 * lazy read on first use would re-enter the logger from inside its own flush.
 * A committed table has no dependency, so they read the registry value.
 * The Swift launcher cannot parse TOML before it has its bundle, and its tests
 * run without the shared tree, so its durations are generated the same way as
 * Identifiers.generated.swift.
 *
 * USAGE:  node tools/codegen/app/codegen-registry-constants.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const { appPath } = require('../../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const SOURCE_REL = 'common/core/timing/data/constants.toml';
const OUTPUT_LUA = appPath('macos/_generated/registry_limits.lua');
const OUTPUT_AHK = appPath('windows/_generated/registry_limits.ahk');
const OUTPUT_SWIFT = appPath(
	'macos/launcher/Sources/ErgoptiPlus/_generated/LauncherTimings.generated.swift'
);
const OUTPUT_SHELL = appPath('linux/_generated/launch_timings.sh');
// usleep takes a 32-bit microsecond count: the longest duration it can carry.
const MAX_LAUNCHER_MS = Math.floor(0xffffffff / 1000);

/** Stops generation with one exact reason. */
function fail(message) {
	console.error(`[ERROR] ${SOURCE_REL}: ${message}`);
	process.exit(1);
}

const registry = toml.parse(fs.readFileSync(appPath(SOURCE_REL), 'utf8'));
const limits = registry.limits;
if (limits === null || typeof limits !== 'object' || Object.keys(limits).length === 0)
	fail('[limits] must be a non-empty section.');
for (const [key, value] of Object.entries(limits)) {
	if (!/^[a-z][a-z0-9_]*_bytes$/.test(key))
		fail(`[limits].${key} must be snake_case and end in _bytes.`);
	if (!Number.isSafeInteger(value) || value < 1)
		fail(`[limits].${key} must be a positive integer.`);
}

const rows = Object.entries(limits)
	.map(([key, value]) => `\t${key} = ${value},`)
	.join('\n');

const lua = `--- _generated/registry_limits.lua
--- AUTO-GENERATED from ${SOURCE_REL}.
--- DO NOT EDIT BY HAND — run \`npm run codegen:registry-constants\` to refresh.

--- ==============================================================================
--- MODULE: Registry Byte Limits (Hammerspoon)
--- DESCRIPTION:
--- The [limits] section of the timing registry as a dependency-free table, for
--- the modules loaded before infra.timings (the logger transport, the TOML cache,
--- the shell runner). Every other module reads the same keys through
--- infra.timings.
---
--- USAGE:
---   local RegistryLimits = require("_generated.registry_limits")
---   local CAP_BYTES = RegistryLimits.count("limits", "process_output_bytes")
--- ==============================================================================

local VALUES = {
${rows}
}

local M = {}

--- The value of one [limits] key, failing fast on a key the registry lacks.
--- @param section string Always "limits": the call shape of infra.timings.count.
--- @param key string The [limits] key.
--- @return integer
function M.count(section, key)
	if section ~= "limits" then
		error(string.format("[registry_limits] only [limits] is generated, not [%s]", tostring(section)))
	end
	local value = VALUES[key]
	if type(value) ~= "number" then
		error(string.format("[registry_limits] missing key [limits].%s in constants.toml", tostring(key)))
	end
	return value
end

return M
`;

// Keys of other sections that Windows code reads before TimingsLoadShared():
// a global or class static initializer of a file the driver includes above
// core/lifecycle/engine/boot.ahk, the disposable UIA worker process, or under the
// headless test runner that loads no registry. Each must be a positive integer.
const EARLY_AHK_KEYS = [
	['adapters', 'uia_worker_start_backoff_max_ms'],
	['adapters', 'uia_worker_spawn_max_memory_load_pct'],
	['adapters', 'uia_worker_spawn_idle_ms'],
	['keystats', 'warm_max_memory_load_pct'],
	['keystats', 'wifi_collect_delay_ms'],
	['keystats', 'wifi_answer_max_age_ms'],
	// The bound a second launch waits for the running copy's controlled exit (MLC-003).
	['ui', 'user_quit_deadline_ms'],
	['ui', 'quit_handshake_margin_ms'],
	['ui', 'second_launch_poll_ms'],
	['ui', 'session_file_max_bytes'],
	['tooltip', 'caret_layer_memory_ms'],
	['tooltip', 'caret_layer_budget_ms'],
	['tooltip', 'caret_follow_min_interval_ms'],
	['tooltip', 'caret_follow_retry_ms']
];
for (const [section, key] of EARLY_AHK_KEYS) {
	const value = registry[section]?.[key];
	if (!Number.isSafeInteger(value) || value < 1)
		fail(`[${section}].${key} must be a positive integer (read by RegistryEarlyGet).`);
}
const earlyRows = EARLY_AHK_KEYS.map(
	([section, key]) => `\t\t"${section}.${key}", ${registry[section][key]}`
).join(',\n');

const ahkRows = Object.entries(limits)
	.map(([key, value]) => `\t\t"${key}", ${value}`)
	.join(',\n');

// The UTF-8 BOM is the first character: AutoHotkey sources carry it.
const ahk = `﻿; _generated/registry_limits.ahk
; AUTO-GENERATED from ${SOURCE_REL}.
; DO NOT EDIT BY HAND — run \`npm run codegen:registry-constants\` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Registry Byte Limits (Windows)
; DESCRIPTION:
; The [limits] section of the timing registry as a dependency-free function,
; for code that runs before TimingsLoadShared(): the detached keystats
; projection worker leaves the driver entry before the boot loads the registry,
; and class static initializers run before any auto-execute body. The few other
; keys such an initializer reads come through RegistryEarlyGet.
; ==============================================================================

/**
 * The value of one [limits] key, failing fast on a key the registry lacks.
 * @param {String} Section Always "limits": the call shape of TimingsGet.
 * @param {String} Key The [limits] key.
 * @returns {Integer}
 */
RegistryLimitsCount(Section, Key) {
	static Values := Map(
${ahkRows})
	if Section != "limits"
		throw ValueError("[registry_limits] only [limits] is generated, not [" . Section . "]")
	if !Values.Has(Key)
		throw ValueError("[registry_limits] missing key [limits]." . Key . " in constants.toml")
	return Values[Key]
}

/**
 * The value of one registry key read before TimingsLoadShared(), failing fast
 * on a key this projection does not carry (codegen-registry-constants.cjs
 * EARLY_AHK_KEYS lists them).
 * @param {String} Section The registry section, the call shape of TimingsGet.
 * @param {String} Key The key within that section.
 * @returns {Integer}
 */
RegistryEarlyGet(Section, Key) {
	static Values := Map(
${earlyRows})
	if !Values.Has(Section . "." . Key)
		throw ValueError("[registry_limits] [" . Section . "]." . Key . " is not projected for early reads")
	return Values[Section . "." . Key]
}
`;

const launcher = registry.launcher;
if (launcher === null || typeof launcher !== 'object' || Object.keys(launcher).length === 0)
	fail('[launcher] must be a non-empty section.');
for (const [key, value] of Object.entries(launcher)) {
	if (!/^[a-z][a-z0-9_]*_ms$/.test(key))
		fail(`[launcher].${key} must be snake_case and end in _ms.`);
	if (!Number.isSafeInteger(value) || value < 1 || value > MAX_LAUNCHER_MS)
		fail(`[launcher].${key} must be an integer from 1 to ${MAX_LAUNCHER_MS} milliseconds.`);
}

/** The Swift member name of a [launcher] key: file_lock_retry_ms -> fileLockRetry. */
function swiftName(key) {
	return key.slice(0, -'_ms'.length).replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase());
}

// The route worker shares the Linux/Windows LLM probe budget, not a launcher copy.
const probeKey = 'managed_proxy_probe_timeout_ms';
const probeMs = registry.llm?.[probeKey];
if (!Number.isSafeInteger(probeMs) || probeMs < 1 || probeMs > MAX_LAUNCHER_MS)
	fail(`[llm].${probeKey} must be an integer from 1 to ${MAX_LAUNCHER_MS} milliseconds.`);

// A leftover runtime gets the bound of its own controlled exit before it is
// force-terminated: the launcher reads the Lua quit deadline, not a copy.
const quitKey = 'user_quit_deadline_ms';
const quitMs = registry.ui?.[quitKey];
if (!Number.isSafeInteger(quitMs) || quitMs < 1 || quitMs > MAX_LAUNCHER_MS)
	fail(`[ui].${quitKey} must be an integer from 1 to ${MAX_LAUNCHER_MS} milliseconds.`);
// A launcher waits this much longer for the running instance's controlled exit.
const marginKey = 'quit_handshake_margin_ms';
const marginMs = registry.ui?.[marginKey];
if (!Number.isSafeInteger(marginMs) || marginMs < 1 || marginMs > MAX_LAUNCHER_MS)
	fail(`[ui].${marginKey} must be an integer from 1 to ${MAX_LAUNCHER_MS} milliseconds.`);

// The launcher's update command router bounds a release tag as the macOS
// driver's update launcher does: one registry key, not a Swift copy.
const tagKey = 'release_tag_characters';
const tagCharacters = registry.adapters?.[tagKey];
if (!Number.isSafeInteger(tagCharacters) || tagCharacters < 2)
	fail(`[adapters].${tagKey} must be an integer of at least 2 characters.`);
// The update consent token is hexadecimal: the launcher draws half as many bytes.
const consentKey = 'update_consent_token_characters';
const consentCharacters = registry.adapters?.[consentKey];
if (
	!Number.isSafeInteger(consentCharacters) ||
	consentCharacters < 32 ||
	consentCharacters % 2 !== 0
)
	fail(`[adapters].${consentKey} must be an even integer of at least 32 characters.`);

const swiftRows = Object.entries(launcher)
	.map(
		([key, value]) =>
			`\tstatic let ${swiftName(key)} = RegistryDuration(section: "launcher", key: "${key}", milliseconds: ${value})`
	)
	.join('\n');

const swift = `// Sources/ErgoptiPlus/_generated/LauncherTimings.generated.swift
// AUTO-GENERATED from ${SOURCE_REL}.
// DO NOT EDIT BY HAND — run \`npm run codegen:registry-constants\` to refresh.

// ==============================================================================
// MODULE: Launcher Timings
// DESCRIPTION:
// The [launcher] section of the timing registry: every sleep and poll interval
// of the launcher, its fixtures and its tests, plus the shared LLM route-probe
// budget and the Lua quit deadline, in the units the sleep APIs take.
// ==============================================================================

import Foundation

/// One registry duration; the section and key name it in diagnostics.
struct RegistryDuration: Sendable {
	let section: String
	let key: String
	let milliseconds: UInt32

	/// For usleep; the generator bounds every value to a 32-bit count.
	var microseconds: useconds_t { useconds_t(milliseconds) * 1_000 }
	/// For Thread.sleep(forTimeInterval:) and deadlines.
	var seconds: TimeInterval { TimeInterval(milliseconds) / 1_000 }
	/// For Task.sleep(nanoseconds:).
	var nanoseconds: UInt64 { UInt64(milliseconds) * 1_000_000 }
}

enum LauncherTimings {
${swiftRows}
	static let managedProxyProbeTimeout = RegistryDuration(section: "llm", key: "${probeKey}", milliseconds: ${probeMs})
	static let userQuitDeadline = RegistryDuration(section: "ui", key: "${quitKey}", milliseconds: ${quitMs})
	static let quitHandshakeMargin = RegistryDuration(section: "ui", key: "${marginKey}", milliseconds: ${marginMs})
}

/// The registry bounds the launcher applies that are not durations.
enum LauncherLimits {
	static let releaseTagCharacters = ${tagCharacters}
	static let updateConsentTokenCharacters = ${consentCharacters}
}
`;

// install/launch.sh cannot read TOML before the daemon's module loader exists;
// a second launch restarting the running daemon waits this bound (MLC-003).
const shell = `# linux/_generated/launch_timings.sh
# AUTO-GENERATED from ${SOURCE_REL}.
# DO NOT EDIT BY HAND — run \`npm run codegen:registry-constants\` to refresh.
# Sourced by install/launch.sh: the running daemon's controlled-exit bound.
ERGOPTI_USER_QUIT_DEADLINE_MS=${quitMs}
ERGOPTI_QUIT_HANDSHAKE_MARGIN_MS=${marginMs}
`;

fs.mkdirSync(path.dirname(OUTPUT_SHELL), { recursive: true });
fs.writeFileSync(OUTPUT_SHELL, shell);
fs.mkdirSync(path.dirname(OUTPUT_LUA), { recursive: true });
fs.writeFileSync(OUTPUT_LUA, lua);
fs.mkdirSync(path.dirname(OUTPUT_AHK), { recursive: true });
fs.writeFileSync(OUTPUT_AHK, ahk);
fs.mkdirSync(path.dirname(OUTPUT_SWIFT), { recursive: true });
fs.writeFileSync(OUTPUT_SWIFT, swift);
console.log(`[OK] ${path.relative(ROOT, OUTPUT_LUA)} (${Object.keys(limits).length} limit(s))`);
console.log(`[OK] ${path.relative(ROOT, OUTPUT_AHK)} (${Object.keys(limits).length} limit(s))`);
console.log(`[OK] ${path.relative(ROOT, OUTPUT_SHELL)} (the Linux relaunch bound)`);
console.log(
	`[OK] ${path.relative(ROOT, OUTPUT_SWIFT)} (${Object.keys(launcher).length + 3} duration(s))`
);
