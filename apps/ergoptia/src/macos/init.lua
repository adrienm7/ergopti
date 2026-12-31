--- init.lua

--- ==============================================================================
--- MODULE: Application Entry Point
--- DESCRIPTION:
--- Loads all modules, discovers TOML hotstring files, then hands off to the
--- menubar UI and file watchers.
---
--- FEATURES & RATIONALE:
--- 1. Orchestration: Bootstraps the environment in a safe, predictable order.
--- 2. File Discovery: Dynamically loads private and public configuration files.
--- ==============================================================================

-- A boot that fails above the guarded post-onboarding section must still be
-- logged and reported to the launcher (core/lifecycle/engine/boot_guard.lua):
-- this file runs itself once more under that guard. Loaded by path, since the
-- shared tree is not on package.path yet.
local boot_guard_argument = ...
do
	local entry = debug.getinfo(1, "S").source:gsub("^@", "")
	local BootGuard = assert(loadfile((entry:match("^(.*)/[^/]+$") or ".")
		.. "/core/lifecycle/engine/boot_guard.lua"))()
	if not BootGuard.is_guarded(boot_guard_argument) then
		BootGuard.run(entry)
		return
	end
end

-- Inject the common root into package.path so that infra/ shims for
-- lib.toml.codec, lib.toml.reader, and lib.toml.writer can resolve their shared modules.
-- This must run before any require() that pulls in those libs.
local logger_shared_root
do
	local _src = debug.getinfo(1, "S").source:gsub("^@", "")
	-- Resolve absolute path when source is relative (Hammerspoon always provides abs)
	local _abs = _src:sub(1, 1) == "/" and _src or (hs.fs and hs.fs.currentDir and hs.fs.currentDir() .. "/" .. _src or _src)
	-- Strip "init.lua" to get the HS driver root. This runs before the shared Lua
	-- root is on package.path, so native_path cannot be required yet; macOS has
	-- no backslash separator, so splitting at slashes alone is the native rule.
	local _hs_root = _abs:match("^(.*)/[^/]+$") or _abs
	-- common/ lives one level up from the HS driver root (in ergopti_plus/)
	local _ergopti_plus = _hs_root:match("^(.*)/[^/]+$") or _hs_root
	logger_shared_root = _ergopti_plus .. "/common"
	local _shared       = logger_shared_root .. ""
	if not package.path:find(_shared, 1, true) then
		package.path = _shared .. "/?.lua;" .. _shared .. "/?/init.lua;" .. package.path
	end

	-- Inject a custom searcher for the bundled touchdevice API so it can be loaded
	-- as its original module name ("hs._asm.undocumented.touchdevice") without
	-- needing to map exact folder structures into package.path / package.cpath.
	local searchers = package.searchers or package.loaders
	if searchers then
		table.insert(searchers, 2, function(modname)
			if type(modname) == "string" and modname:match("^hs%._asm%.undocumented%.touchdevice") then
				local sub = modname:match("^hs%._asm%.undocumented%.touchdevice%.(.+)$")
				local base = _hs_root .. "/vendor/hs_asm/undocumented/touchdevice/"
				if not sub then
					return loadfile(base .. "init.lua")
				else
					local so_path = base .. sub .. ".so"
					local func_name = "luaopen_" .. modname:gsub("%.", "_")
					local f = package.loadlib(so_path, func_name)
					if f then return f end
					-- Fallback symbol name if compiled differently
					local f2 = package.loadlib(so_path, "luaopen_hs__asm_undocumented_touchdevice_" .. sub)
					if f2 then return f2 end
					return "\n\tno file '" .. so_path .. "' (custom searcher)"
				end
			end
		end)
	end

	-- A developer app (core/lifecycle/engine/dev_source.lua) runs this clone, which holds no
	-- LuaSocket: the build stages it into the app payload only. A root that does
	-- not name this driver is left to the instance admission below, which
	-- refuses the process.
	local dev_ok, dev_root = pcall(function() return require("core.lifecycle.engine.dev_source").root() end)
	if dev_ok and dev_root and searchers then
		local DevSource = require("core.lifecycle.engine.dev_source")
		local payload = DevSource.payload_driver_dir(hs.processInfo and hs.processInfo.bundlePath)
		table.insert(searchers, 2, DevSource.payload_searcher(payload, loadfile, package.loadlib))
	end
end

-- Before the first module load: every later `require`, lazy ones included, then
-- skips Hammerspoon's wrapper, which costs 300 us per call on the main thread.
local direct_require_installed = require("core.lifecycle.engine.direct_require").install(_G)

-- Before the catalogue and the modules fill the heap: Lua's default pacing holds
-- a few key presses for most of each collection cycle.
require("core.lifecycle.engine.collector_pacing").apply()





-- ===============================
-- ===============================
-- ======= 0/ Logger Setup =======
-- ===============================
-- ===============================

-- Must run BEFORE any require() to suppress "Enabled hotkey ⌃X" spam at startup
-- hs.hotkey hardcodes its logger level to "debug" via hs.logger.new("hotkey", "debug"),
-- so defaultLogLevel/setGlobalLogLevel have no effect
-- We intercept hs.logger.new() to force "warning" for known noisy internal modules before they are loaded
-- Uncomment the guard below to restore full hs.* logging when debugging Hammerspoon internals
do
	local _orig_new = hs.logger.new
	hs.logger.new = function(id, level, ...)
		if id == "hotkey" or id == "window.filter" then level = "warning" end
		return _orig_new(id, level, ...)
	end
end

local Logger             = require("core.logger.engine.logger")
-- Admit canonical privacy before any dependency can publish an error or path.
do
	local admitted = pcall(function()
		local raw = require("core.logger.adapters.boot_journal").read_privacy_policy(logger_shared_root)
		Logger.initialize_privacy(raw)
	end)
	if not admitted then
		pcall(function()
			require("diagnostics.adapters.boot_fatal").report("logger_privacy", "Canonical log privacy admission refused.", nil)
		end)
		pcall(print, "[logger] Privacy initialization refused; bootstrap not continued.")
		os.exit(1)
		return
	end
end
local Storage            = require("core.fs.adapters.storage")
if not direct_require_installed then
	Logger.warn("init", "Hammerspoon exposes no rawrequire: each require keeps costing about 300 us on the main thread.")
end

-- Instance admission comes before every settings write, timer, watcher and
-- path resolution: a process that may not run the driver must leave no trace
-- beyond its refusal line (see core/lifecycle/engine/reload/instance_admission.lua).
do
	local InstanceAdmission = require("core.lifecycle.engine.reload.instance_admission")
	local process_info = type(hs.processInfo) == "table" and hs.processInfo or {}
	local admission_mode = Logger.classify_async_sink_boot_environment()
	-- An unanswerable identity is treated as foreign: refusing never quits a process
	local identity_ok, local_source = pcall(function() return require("updater.engine").is_local_source() end)
	if not identity_ok then
		Logger.error("init", "Runtime identity unavailable; treating this Hammerspoon as foreign: %s.",
			tostring(local_source))
	end
	local packaged_runtime = identity_ok and local_source == false
	local decision = InstanceAdmission.decide(admission_mode, packaged_runtime)
	if decision ~= InstanceAdmission.ADMIT then
		local launcher_ok, launcher_app = pcall(function()
			return require("platform.focus.running_application").by_bundle_id(InstanceAdmission.LAUNCHER_BUNDLE_ID)
		end)
		-- A lookup that answered « not running » is not an unanswered one
		local launcher_running = "unknown"
		if launcher_ok then launcher_running = launcher_app ~= nil end
		local identity = InstanceAdmission.describe({
			pid = process_info.processID,
			bundle_id = process_info.bundleID,
			bundle_path = process_info.bundlePath,
			launcher_running = launcher_running,
		})
		local timers_ok, timers_err = pcall(function() require("core.events.timer_scheduler").cancelAll() end)
		if not timers_ok then
			Logger.error("init", "Refused instance could not cancel its timers: %s.", tostring(timers_err))
		end
		if InstanceAdmission.may_exit_process(decision) then
			Logger.warn("init", "Refusing a second app runtime started without the launcher (%s); "
				.. "exiting before any module starts.", identity)
			require("core.logger.adapters.boot_journal").append("WARNING",
				"Stray app runtime refused before boot: " .. identity .. ".")
			os.exit(0)
			return
		end
		Logger.warn("init", "The app's driver not started in this Hammerspoon (%s, launcher authority %s); "
			.. "it keeps running without the driver.", identity, tostring(admission_mode))
		if InstanceAdmission.shows_dialog(decision) then
			local shown_ok, shown_err = pcall(function()
				local i18n_boot = require("core.i18n.engine.i18n")
				i18n_boot.set_locale_injector(function(code) require("core.i18n.engine.locale").set_locale(code) end)
				i18n_boot.init()
				hs.dialog.blockAlert(i18n_boot.get("launcher.fatal.title"),
					i18n_boot.get("startup.native_logger_unavailable"), i18n_boot.get("common.ok"))
			end)
			if not shown_ok then
				Logger.error("init", "Foreign Hammerspoon refusal dialog could not be shown: %s.", tostring(shown_err))
			end
		end
		return
	end
end
-- The builds before the single folder name kept paths.toml and the default
-- configuration folder elsewhere; they move once, here: after the instance
-- admission, so a refused process leaves every folder as it found it, and
-- before the breadcrumb, the logs and config_paths read them.
-- A refused move stops the boot with a message in the user's language: the
-- driver must never start on the new, empty folders (fail fast, 2026-12-16).
do
	local LegacyFolderMigration = require("core.fs.adapters.legacy_folder_migration")
	if LegacyFolderMigration.stop_on_failure(LegacyFolderMigration.run(Logger)) then
		Logger.error("init", "Boot stopped: a legacy folder could not be moved; the next start retries.")
		return
	end
end
local TimerScheduler     = require("core.events.timer_scheduler")
if Storage.migrate_legacy_namespace() ~= true then
	Logger.error("init", "Legacy settings namespace migration did not commit; only namespaced values will be used.")
end
local SyntheticInput     = require("platform.input.synthetic_input")
local AccessibilityPermission = require("onboarding.adapters.accessibility_permission")
local AccessibilityWait       = require("onboarding.engine.accessibility_wait")
local AccessibilityMonitor    = require("onboarding.engine.accessibility_monitor")
local EventTapGate            = require("keyboard.adapters.event_tap_gate")
-- Settled before the first module that starts an event tap as it loads: without
-- the permission every tap waits at the gate, and the rest of the boot goes on.
if AccessibilityPermission.is_trusted() == false then EventTapGate.close("not granted at start") end
local LOG                = "init"

-- Single source of truth (F-LOW-11): ke_lifecycle.lua owns and exports this
-- constant since it is the sole reader; init.lua only ever writes it. A
-- future rename in only one file used to silently desync the boot-readiness
-- notification with no error — reading it here instead of re-declaring the
-- literal makes that impossible.
local HS_BOOT_READY_SETTING_KEY = require("keyboard.adapters.karabiner.ke_lifecycle").HS_BOOT_READY_SETTING_KEY

-- Loaded before any config-dependent Karabiner module so the early shutdown
-- callback can revoke an already-prepared generation even if a later require
-- aborts boot. Requiring the controller is side-effect free; init/start happen
-- only inside platform.remap after its own validation.
local ok_lease_controller, LeaseController = pcall(require, "keyboard.adapters.karabiner.lease_controller")
if not ok_lease_controller then
	LeaseController = nil
	Logger.error(LOG, "Exact Karabiner lease controller failed to load — remapping remains fail-closed.")
end

-- Guard setting consumed by KE lifecycle notifications. It is set to false at
-- boot start and flipped to true only once init has fully completed.
Storage.set(HS_BOOT_READY_SETTING_KEY, false)

-- Restore the persisted log level through the manifest declaration: any of its
-- eight names, else its default (INFO) with a warning, as on Windows and Linux
-- (logger parity audit LOG-01; this block used to accept four names and boot at
-- DEBUG otherwise).
do
	local Keys = require("settings.engine.keys")
	local entry = require("menu.engine.manifest_reader").find_entry_by_path(Keys.KEY.SCRIPT_LOG_LEVEL)
	Logger.apply_level_setting(Storage.get(Keys.LEAF.LOG_LEVEL), entry)
end

-- Global user-notification logging bridge.
-- Any module using hs.notify.new() is traced in Logger.info, by shape only: a
-- notification's text can quote a command's stderr meant for the user alone
-- (NUI-004).
do
	if hs.notify and type(hs.notify.new) == "function" and hs.notify.__ergopti_info_wrapped ~= true then
		local _orig_notify_new = hs.notify.new
		hs.notify.new = function(opts, ...)
			if type(opts) == "table" then
				local t = tostring(opts.title or "")
				local b = tostring(opts.informativeText or "")
				if t ~= "" or b ~= "" then
					Logger.info("notify", "User notification created: title %d byte(s), body %d byte(s).", #t, #b)
				end
			end
			return _orig_notify_new(opts, ...)
		end
		hs.notify.__ergopti_info_wrapped = true
	end
end

-- Boot-phase profiler — ported from the AHK driver. Begin timing as early as the
-- logger is ready so every subsequent Boot.mark() reports its delta + running
-- total in the boot log, making a slow startup self-diagnosing (no profiler attach).
local Boot               = require("core.logger.engine.boot_profiler")
local BootJournal        = require("core.logger.adapters.boot_journal")
local ReloadBreadcrumb   = require("diagnostics.adapters.reload_breadcrumb")
-- A controlled reload's trail ends with this line when a boot followed it
-- (field run 2026-10-30 21:06: the reload lost the app and no boot followed).
ReloadBreadcrumb.record_boot()
-- Observe the in-process getter before onboarding can defer the rest of boot.
local scripting_observed, scripting_written = pcall(BootJournal.record_native_scripting_state, hs)
if scripting_observed ~= true or scripting_written ~= true then
	BootJournal.append("INFO", "Native scripting server witness publication unacknowledged.")
end
Boot.begin()
Boot.trace_requires()

--- Records one boot fact in the log and in the synchronous boot journal, which
--- reaches launcher.log until the configured log folder is committed. Callers
--- pass names, paths and states only, never typed text or credentials.
--- @param fmt string Format string.
--- @param ... any Format arguments.
local function boot_note(fmt, ...)
	local message = string.format(fmt, ...)
	Logger.info(LOG, "%s", message)
	BootJournal.append("INFO", message)
end

do
	local present, missing = require("core.lifecycle.engine.launcher_environment").presence()
	boot_note("Launcher environment keys present: %s; missing: %s.",
		#present > 0 and table.concat(present, ", ") or "none",
		#missing > 0 and table.concat(missing, ", ") or "none")
end
Boot.stage("Core module requires")

local i18n               = require("core.i18n.engine.i18n")
local locale_mod         = require("core.i18n.engine.locale")
local crash_reporter     = require("diagnostics.engine.reports.crash_reporter")
local reload_guard       = require("core.lifecycle.engine.reload.guard")
local pause_handoff      = require("core.lifecycle.engine.reload.pause_handoff")
local EmergencyExit      = require("core.lifecycle.engine.shutdown.emergency_exit")
local TerminationCoordinator = require("core.lifecycle.engine.shutdown.termination_coordinator")
local TeardownTransaction = require("core.lifecycle.engine.shutdown.teardown_transaction")
local StartupTransaction = require("core.lifecycle.engine.startup_transaction")
local BootFatal          = require("diagnostics.adapters.boot_fatal")

-- Tell a reload apart from a real quit. The coordinator marks the sentinel only
-- after the old exact Karabiner token is fenced and immediately before the real
-- reload. Shared Karabiner processes remain live; the old app lease does not.
-- Taken before the clear: a reload this boot follows is measured at its end.
local _reload_started_epoch_ms = reload_guard.take_started()
reload_guard.clear()
local _native_hs_reload = hs.reload
hs.reload = function(...)
	-- A boot error before coordinator wiring cannot have started a Karabiner
	-- generation. Preserve the native recovery path instead of trapping the user
	-- in a half-loaded Lua VM whose reload wrapper can only reject.
	if type(TerminationCoordinator.is_initialized) ~= "function"
		or TerminationCoordinator.is_initialized() ~= true then
		return _native_hs_reload(...)
	end
	-- The language switch, the paths editor and every other direct caller reload
	-- here: tell the user at once, as the menu's Reload row does, or the click
	-- looks ignored for the seconds the new VM takes to start.
	local notified, notify_err = pcall(function()
		return require("core.ui.engine.notifications").notify(i18n.get("menu.reloading"), nil, "info")
	end)
	if not notified then
		Logger.warn(LOG, "Reload notification failed: %s.", tostring(notify_err))
	end
	return TerminationCoordinator.request_reload("hammerspoon_reload", ...)
end

-- Wire i18n → locale so set_locale() updates the JSON loader's active locale.
-- Must run before any menu builder calls i18n.get() or locale_mod.get().
i18n.set_locale_injector(function(code) locale_mod.set_locale(code) end)
i18n.init()

local CONFIG_PATH_BOOT_FAILURE =
	"Config-path initialization did not commit — startup aborted before input or remap activation."

--- Shows a modal fatal dialog that stays until dismissed. Used only when no
--- launcher report channel exists; under the launcher, its own modal alert owns
--- the presentation because this process is about to exit.
--- @param message string Localized user-facing explanation.
--- @param stage string Stable boot stage name.
local function show_blocking_fatal_dialog(message, stage)
	local shown_ok, shown_err = pcall(function()
		hs.dialog.blockAlert(
			i18n.get("launcher.fatal.title"),
			string.format("%s\n\n%s", tostring(message), tostring(stage)),
			i18n.get("launcher.fatal.quit"))
	end)
	if not shown_ok then
		Logger.error(LOG, "Standalone fatal dialog could not be shown: %s.", tostring(shown_err))
	end
end

--- Reports a pre-runtime boot failure, releases an optional early capability,
--- and terminates the embedded Hammerspoon process. The report is made durable
--- and handed to the launcher's modal alert BEFORE os.exit(): a Logger line
--- queued for the native worker, or a transient alert, dies with the process.
--- @param stage string Stable boot stage name shown to the user and in logs.
--- @param detail string Developer-facing diagnostic.
--- @param alert_key string|nil Localized user-facing alert key.
--- @param before_exit function|nil Optional exact early-owner cleanup.
local function abort_pre_runtime_boot(stage, detail, alert_key, before_exit)
	local message = i18n.get(alert_key or "dialog.fatal_error.cannot_start")
	local launcher_notified = BootFatal.report(stage, detail, message)
	-- Modules required before the abort may already poll (the KC ledger bridge
	-- arms a timer and a path watcher at load). A modal dialog keeps the run
	-- loop turning, so they are stopped first or they write to the shared log
	-- for as long as the dialog stays up.
	local quiet_ok, quiet_err = pcall(function()
		if TimerScheduler.cancelAll() ~= true then error("a native timer refused to stop") end
		local kc_bridge = package.loaded["metrics.adapters.kc_bridge"]
		if type(kc_bridge) == "table" and kc_bridge.stop() ~= true then
			error("the KC ledger bridge did not stop")
		end
	end)
	if not quiet_ok then
		Logger.error(LOG, "Pre-runtime boot abort could not stop every producer: %s.", tostring(quiet_err))
	end
	if before_exit ~= nil then
		local cleanup_ok, cleanup_result = xpcall(before_exit, debug.traceback)
		if not cleanup_ok or cleanup_result ~= true then
			Logger.error(LOG, "Pre-runtime boot cleanup did not settle before fatal exit: %s.",
				tostring(cleanup_result))
		end
	end
	if not launcher_notified then show_blocking_fatal_dialog(message, stage) end
	os.exit(1)
end

local config_paths       = require("settings.engine.paths")
Boot.mark("Core module requires")
Boot.stage("Path: config dir + paths.toml (config_paths.init)")





-- ==================================
-- ==================================
-- ======= 2/ Path Resolution =======
-- ==================================
-- ==================================

-- Initialize the paths module EARLY (before karabiner/keystats modules load)
-- so they can access the user-configured config_dir instead of using fallbacks
local script_path = debug.getinfo(1, "S").source
if script_path:sub(1, 1) == "@" then script_path = script_path:sub(2) end

local base_dir = require("core.fs.engine.native_path").directory_prefix(script_path) or "./"

-- Boot initialises the RESOLVER, not the path editor: every consumer below
-- resolves through it, and none of them draws a UI. The editor's reload
-- callback is wired later by menu/ui/init.lua, which is the only caller that
-- can act on it.
local config_paths_ready = config_paths.init(base_dir)
if config_paths_ready ~= true then
	abort_pre_runtime_boot("config_paths", CONFIG_PATH_BOOT_FAILURE, "dialog.fatal_error.cannot_start")
	return
end
-- A restore of the settings a power cut stopped is undone before any of them is read.
require("updater.engine.config_backup").recover()
-- config.toml's [script] rows (locale, log level, error window) win over the
-- saved values at start, as on Windows. i18n started above from the saved
-- locale, before the config path existed, so it adopts the configured one now,
-- before any menu is built.
require("settings.engine.scope.script_scope").adopt_configured()
i18n.adopt_saved_locale()
require("updater.engine.config_backup").tell_undone()
-- Configuration consumers may perform reads during require; path ownership comes first.
local gestures           = require("gestures.engine")
local keymap             = require("hotstrings.engine.expander")
require("hotstrings.engine.template.runtime").set_palette(function() return require("hotstrings.ui.hotstring_palette") end)
local ManifestReader     = require("menu.engine.manifest_reader")
-- Wire keymap → locale so every ★ of a translated string shows the live magic
-- key as « ★ (ù) », the shared display rule (hotstrings/engine/magic_key_display.lua).
-- Read from the manifest rather than from the `magic_key` local: that one is
-- declared ~500 lines below, so naming it here would capture the GLOBAL of the
-- same name — nil — and every ★ substitution would silently render empty. Same
-- trap as project-lua-closure-before-local-nil-global.
locale_mod.set_display_provider(function(text, key)
	local trigger = keymap.get_trigger_char and keymap.get_trigger_char()
		or ManifestReader.default_for(require("settings.engine.keys").KEY.HOTSTRINGS_TRIGGER_CHAR)
	return require("hotstrings.engine.magic_key_display").display_text(text, trigger, key)
end)
-- Expose keymap in the global table so the Hammerspoon console can call
-- keymap.perf_report_all() / perf_enable() / perf_reset() without
-- having to type out require("hotstrings.engine.expander") each time.
_G.keymap = keymap
local shortcuts          = require("shortcuts.engine")
local dynamic_hotstrings = require("hotstrings.engine.dynamic")

boot_note("Config dir resolved: %s (%s).", tostring(config_paths.get_config_dir()),
	BootJournal.describe_path(config_paths.get_config_dir()))
Boot.mark("Path: config dir + paths.toml (config_paths.init)")
Boot.stage("Path: log file open (retention purge deferred)")

-- Re-point the logger to the logs folder (LogsDirPath, or
-- ~/Library/Logs/<app folder>/) now that paths.toml is read. Earlier boot lines
-- went to the fallback file in the default folder.
-- (The old-log retention purge is scheduled off the boot path inside this call.)
do
	local log_folder = config_paths.get_logs_dir()
	local log_folder_usable, log_folder_err = Logger.init_log_path(log_folder, 14)
	boot_note("Log folder chosen: %s (%s; usable: %s%s).", log_folder, BootJournal.describe_path(log_folder),
		tostring(log_folder_usable == true), log_folder_err and (", " .. tostring(log_folder_err)) or "")
end
Boot.mark("Path: log file open (retention purge deferred)")
Boot.stage("Path: native asynchronous logger transport committed")

-- The launcher exports one indivisible identity+logger authority. Complete
-- absence and every partial/stale subset fail closed: the full driver may never
-- arm an input owner while its logger can still perform synchronous I/O on the
-- Hammerspoon callback loop. Developer runs must therefore use the launcher too.
local function abort_logger_boot(stage, detail)
	abort_pre_runtime_boot(
		stage,
		string.format(
			"Native asynchronous logger transport unavailable — startup aborted before input: %s.",
			tostring(detail)),
		"startup.native_logger_unavailable",
		Logger.stop_async_sink)
end

local logger_boot_mode, logger_boot_policy_err = Logger.classify_async_sink_boot_environment()
if logger_boot_mode ~= "managed" then
	local refusal_detail = logger_boot_policy_err
	if logger_boot_mode == "standalone" then
		refusal_detail = "native logger authority absent; launch the full driver through the ErgoptiPlus launcher"
	end
	abort_logger_boot("native_logger_environment", refusal_detail)
	return
end

-- The native launcher binds its authenticated loopback worker before spawning
-- Hammerspoon. Commit the socket and pump while boot can still fail closed
-- without exposing an eventtap. Runtime producers then only enqueue memory.
local async_log_ready, async_log_err = Logger.start_async_sink(TimerScheduler)
if async_log_ready ~= true then
	abort_logger_boot("native_logger_transport", async_log_err)
	return
end
-- The native worker accepted the configured folder: the daily log there is now
-- the readable trail, so launcher.log keeps only fatal lines from here on.
BootJournal.set_user_log_ready(true)
boot_note("Native logger handshake committed: the launcher worker owns %s.", Logger.logs_dir())

-- The Karabiner lease, the uninstaller and automatic startup accept only the
-- launcher whose exported path equals the one derived from this Lua tree. Its
-- outcome is logged before onboarding can defer boot, so an install location
-- that breaks the exact-path proof (a translocated or symlinked application
-- folder) is named at the first launch instead of at the first lease.
-- The launcher moved the app to ~/Applications and only an administrator can remove the copy it left: say so
-- once, as soon as the locale is loaded (updater/engine/relocation_leftover.lua).
require("updater.engine.relocation_leftover").announce({
	getenv = os.getenv,
	notify = function(title, body, kind) return require("core.ui.engine.notifications").notify(title, body, kind) end,
	i18n = i18n,
})

do
	local helper_path, helper_error = require("keyboard.adapters.karabiner.lease_helper").resolve()
	if helper_path then
		boot_note("Launcher helper resolved: %s.", helper_path)
	else
		Logger.warn(LOG, "Launcher helper refused: %s.", tostring(helper_error))
		BootJournal.append("WARNING", "Launcher helper refused: " .. tostring(helper_error) .. ".")
	end
end

-- Arm repeat collapsing (logger SPEC § 4.2) now that its summaries have a
-- durable destination, and before any periodic source starts. Its flush tick is
-- a TimerScheduler timer, so teardown cancels it with every other one; a refusal
-- only costs collapsing, so it is reported and boot continues.
do
	local repeat_armed, repeat_err = Logger.enable_repeat_collapsing(TimerScheduler)
	if repeat_armed ~= true then
		Logger.error(LOG, "Repeat collapsing could not be armed; periodic lines stay uncollapsed: %s.",
			tostring(repeat_err))
	end
end
Boot.mark("Path: native asynchronous logger transport committed")
Boot.stage("Path: runtime error capture installed")

-- Make the file log self-sufficient: capture errors that Hammerspoon would
-- otherwise only print to its (unexportable, far-too-noisy) Console. Wraps
-- hs.timer callbacks so a throw inside one is logged with a traceback instead of
-- vanishing into the runloop (the failure mode that silently killed predictions
-- and the LLM boot sequence), and tees print() into the file. Installed right
-- after the log path is known so every capture lands in today's dated file.
Logger.install_runtime_error_capture()
Boot.mark("Path: runtime error capture installed")
Boot.stage("Factory-reset recovery reconciled")

-- A factory-reset transaction moves user configuration immediately before its
-- controlled reload handoff. Reconcile its durable decision before onboarding,
-- overrides, preferences, or any default seeding can observe those paths.
local reset_recovery_ok, reset_recovery_result = xpcall(function()
	local FactoryResetJournal = require("settings.engine.factory_reset_journal")
	local config_path = config_paths.get("ConfigTomlPath")
	local journal_path = FactoryResetJournal.path_for(config_path)
	local owner, owner_detail = FactoryResetJournal.create(journal_path)
	if type(owner) ~= "table" then error(owner_detail or "factory-reset journal owner unavailable") end
	if owner:reconcile() ~= true then error("factory-reset journal reconciliation refused") end
	return true
end, debug.traceback)
if not reset_recovery_ok or reset_recovery_result ~= true then
	abort_pre_runtime_boot(
		"factory_reset_recovery",
		"Factory-reset recovery did not settle before configuration load: "
			.. tostring(reset_recovery_result),
		"dialog.fatal_error.cannot_start",
		Logger.stop_async_sink
	)
	return
end
Boot.mark("Factory-reset recovery reconciled")
Boot.stage("TOML hotstring cache wired")

-- TOML hotstring snapshot cache. The shared parser walks every source byte by
-- hand, which dominates the "Hotstring groups registered" boot phase; caching the
-- parsed result as a precompiled Lua chunk makes every boot with unchanged files
-- load ~10x faster. Wired here — before any keymap.load_toml — so the first boot
-- after a file change re-parses and refreshes the snapshot, every later boot reads
-- it, and the same-boot delay-reading pass also hits the snapshot. Kept in an
-- adapter so common/ stays filesystem-free (the reader sees only a load/store hook).
--
-- The snapshots live in the user's Caches folder. They lived under hs.configdir,
-- which is the signed application bundle once installed: every boot created
-- cache/toml_hotstrings inside it (hardening-b-installed-layout), altering a
-- sealed bundle where it was writable and losing the cache where it was not.
-- Declared here rather than inline because the file watchers must still EXCLUDE
-- this directory whenever a source checkout's watched tree contains it; two
-- spellings of the path is how the writer and the watcher would drift apart.
local TOML_CACHE_DIR = nil
do
	local home = os.getenv("HOME")
	if type(home) == "string" and home ~= "" then
		TOML_CACHE_DIR = home .. "/" .. require("core.fs.engine.app_dirs").macos.cache_relative .. "/toml_hotstrings"
	end
end
do
	local ok_cache, toml_cache = pcall(require, "core.fs.adapters.toml_cache")
	if ok_cache and type(toml_cache) == "table" and type(toml_cache.init) == "function" then
		toml_cache.init(TOML_CACHE_DIR)
		local ok_reader, toml_reader = pcall(require, "core.text.engine.toml.reader")
		if ok_reader and type(toml_reader) == "table" and type(toml_reader.set_cache_provider) == "function" then
			toml_reader.set_cache_provider(toml_cache)
		end
	else
		Logger.warn(LOG, "TOML hotstring cache adapter unavailable — falling back to full parsing.")
	end
end
Boot.mark("TOML hotstring cache wired")
Boot.stage("Config-dependent module requires")

-- Forward-declared so the shutdown callback below can capture it as an upvalue.
-- A reference written above the `local` would bind the nil global of the same
-- name instead, and the teardown would silently never touch Karabiner.
local karabiner
local LauncherGuard
local _termination_coordinator_ready = false
local _local_teardown_state = TeardownTransaction.new_state()
local _local_teardown_started = false
-- One record per local owner whose stop completes asynchronously (MLX server,
-- owned Ollama daemon): the root teardown awaits each exact callback before
-- its synchronous steps run.
local _awaited_teardown_owners = {
	mlx = { pending = false, settled = false },
	ollama = { pending = false, settled = false },
}
-- Set only after the controlled path has drained and released the logger. The
-- native shutdown callback still fires for hs.reload(); without this fence it
-- would reopen the synchronous fallback sink and request the already-STOPPED
-- lease a second time after the coordinator's final ACK boundary.
local _controlled_terminal_finalized = false

--- Delivers a lifecycle completion without letting an async callback exception
--- disappear into the Hammerspoon Console.
local function invoke_lifecycle_callback(label, callback, ...)
	if type(callback) ~= "function" then return end
	local args = table.pack(...)
	local ok, err = xpcall(function()
		callback(table.unpack(args, 1, args.n))
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "%s callback failed: %s", tostring(label), tostring(err))
	end
end

--- Requests the exact token-scoped lease fence. A controller that has not been
--- initialized cannot own a generation in this Lua VM, which matters for the
--- first-run wizard: its reload occurs before platform.remap.init().
--- @param reason string Stable diagnostic reason.
--- @param on_done function|nil Callback fn(ok, detail).
--- @return boolean accepted
local function request_exact_lease_revoke(reason, on_done)
	local callback_fired = false
	local callback_succeeded = false
	local function finish(ok, detail)
		if callback_fired then
			Logger.warn(LOG, "Duplicate root lease-revocation completion ignored.")
			return
		end
		callback_fired = true
		callback_succeeded = ok == true
		invoke_lifecycle_callback("Root lease revocation", on_done, ok == true, detail)
	end

	if type(LeaseController) ~= "table" or type(LeaseController.status) ~= "function" then
		-- A controller module that failed to load could not have spawned the exact
		-- native guardian in this Lua generation. Any guardian inherited from the
		-- previous VM independently observes its old stdin EOF.
		finish(true, "controller-unavailable-no-generation")
		return true
	end
	if type(LeaseController.is_initialized) == "function" then
		local initialized_ok, initialized = xpcall(LeaseController.is_initialized, debug.traceback)
		if not initialized_ok then
			Logger.error(LOG, "Exact Karabiner lease initialization query failed: %s", tostring(initialized))
			finish(false, "lease-init-status-failed")
			return false
		end
		if initialized ~= true then
			finish(true, "controller-uninitialized-no-generation")
			return true
		end
	end
	local status_ok, phase = xpcall(LeaseController.status, debug.traceback)
	if not status_ok then
		Logger.error(LOG, "Exact Karabiner lease status query failed: %s", tostring(phase))
		finish(false, "lease-status-failed")
		return false
	end
	if phase == "uninitialized" then
		finish(true, "controller-uninitialized-no-generation")
		return true
	end

	if karabiner and type(karabiner.revoke) == "function" then
		local call_ok, accepted_or_err = xpcall(function()
			return karabiner.revoke(reason, finish)
		end, debug.traceback)
		if call_ok then
			if accepted_or_err ~= true and not callback_fired then
				finish(false, "module-rejected")
			end
			if callback_fired then return callback_succeeded end
			return accepted_or_err == true
		end
		Logger.error(LOG,
			"Karabiner module lease revocation raised: %s — using the controller fallback.",
			tostring(accepted_or_err))
	end

	if type(LeaseController.stop) ~= "function" then
		finish(false, "controller-stop-unavailable")
		return false
	end
	local call_ok, accepted_or_err = xpcall(function()
		return LeaseController.stop(reason .. "_fallback", finish)
	end, debug.traceback)
	if not call_ok then
		Logger.error(LOG, "Controller fallback lease revocation raised: %s", tostring(accepted_or_err))
		if not callback_fired then finish(false, "controller-stop-raised") end
		return false
	end
	if accepted_or_err ~= true and not callback_fired then
		finish(false, "controller-stop-rejected")
		return false
	end
	if callback_fired then return callback_succeeded end
	return true
end

-- The once-only quit step that applies the pause layout (ui.menu.quit_layout).
local quit_layout_step = require("layouts.ui.menu.quit_layout").create({
	resolve_menu = function() return package.loaded["menu.ui"] end,
	logger = Logger,
})

-- Retain the actual scheduler ports before any controlled-stop owner callback.
local physical_teardown_schedule = rawget(TimerScheduler, "after")
local physical_teardown_cancel = rawget(TimerScheduler, "cancel")

--- Awaits only an already loaded physical history owner before local teardown.
--- The completion callback is framed; a committed continuation proves retirement
--- after unwind without loading or activating a dormant session.
--- @param on_teardown_ready function|nil Retained controlled-termination callback.
--- @return boolean accepted
--- @return string|nil state Pending while an exact owner is retained.
local function settle_loaded_physical_owner(on_teardown_ready)
	-- A loaded physical owner must retire while its source/accounting dependencies
	-- are still live. This port never loads or initializes the dormant module.
	local physical = _local_teardown_state.physical
	if physical == nil then
		local owner = rawget(package.loaded, "metrics.engine.capture.physical_history_session")
		if owner == nil then
			physical = { settled = true }
		else
			if type(owner) ~= "table" then return false end
			local stop = rawget(owner, "stop")
			local retired = rawget(owner, "retired")
			if type(stop) ~= "function" or type(retired) ~= "function" then
				Logger.error(LOG, "Physical teardown refused: loaded owner ports are unavailable.")
				return false
			end
			local schedule = physical_teardown_schedule
			local cancel = physical_teardown_cancel
			if type(schedule) ~= "function" or type(cancel) ~= "function" then return false end
			physical = { owner = owner, stop = stop, retired = retired, schedule = schedule, cancel = cancel }
		end
		_local_teardown_state.physical = physical
	end
	local function current()
		local owner = rawget(package.loaded, "metrics.engine.capture.physical_history_session")
		if physical.owner == nil then return owner == nil end
		return rawequal(owner, physical.owner)
			and rawequal(rawget(physical.owner, "stop"), physical.stop)
			and rawequal(rawget(physical.owner, "retired"), physical.retired)
			and rawequal(rawget(TimerScheduler, "after"), physical.schedule)
			and rawequal(rawget(TimerScheduler, "cancel"), physical.cancel)
	end
	if physical.failed or not current() then physical.failed = true; return false end
	if not physical.settled then
		if physical.pending or physical.probing then return true, "pending" end
		physical.probing = true
		local retired_ok, retired = pcall(physical.retired)
		physical.probing = false
		if not current() or not retired_ok or type(retired) ~= "boolean" then
			physical.failed = true
			return false
		end
		if retired == true then
			physical.settled = true
		else
			if type(on_teardown_ready) ~= "function" then return false end
			physical.pending = true
			local callback_claimed = false
			local notification_claimed = false
			local function finish(settled)
				if notification_claimed then return false end
				notification_claimed = true
				local permitted = settled == true and current()
				physical.pending = false
				physical.settled = permitted
				physical.failed = not permitted
				local notified, result = pcall(on_teardown_ready, permitted)
				if not current() or not notified or result == false then
					physical.failed = true
					physical.settled = false
					return false
				end
				return permitted
			end
			local function on_physical_stopped(settled)
				if callback_claimed then return false end
				callback_claimed = true
				if settled ~= true or not current() then return finish(false) end
				-- The owner's completion callback is itself a held frame. One
				-- committed continuation checks retirement only after that unwind.
				local continuation
				local schedule_ok, handle, committed = pcall(physical.schedule, 0, function()
					if notification_claimed then return end
					if not current() or continuation == nil then finish(false); return end
					local cancel_ok, cancelled = pcall(physical.cancel, continuation)
					if not current() or not cancel_ok or cancelled ~= true then finish(false); return end
					local query_ok, complete = pcall(physical.retired)
					if not current() or not query_ok or complete ~= true then finish(false); return end
					finish(true)
				end)
				continuation = handle
				physical.continuation = handle
				if not current() or not schedule_ok or committed ~= true or type(handle) ~= "table" then
					if schedule_ok and type(handle) == "table" then
						pcall(physical.cancel, handle)
					end
					return finish(false)
				end
				return true
			end
			local stop_ok, accepted = pcall(physical.stop, on_physical_stopped)
			if not current() then
				if physical.continuation ~= nil then pcall(physical.cancel, physical.continuation) end
				finish(false)
				return false
			end
			-- A retained exact synchronous callback outranks a later stop error;
			-- it still needs its after-unwind retirement proof before proceeding.
			if callback_claimed then return true, "pending" end
			if not stop_ok or accepted ~= true then
				physical.pending = false
				physical.failed = true
				Logger.error(LOG, "Physical teardown stop was refused.")
				return false
			end
			return true, "pending"
		end
	end

	return true
end

--- Starts or observes one asynchronous owner stop for the root teardown.
--- The owner's module (ui.menu.menu_llm) calls back once with the exact result;
--- that callback alone authorizes the coordinator's retry of the whole pass.
--- @param owner table `{ key, label, method }` of `_awaited_teardown_owners`.
--- @param on_teardown_ready function|nil Coordinator readiness callback.
--- @return boolean accepted
--- @return string|nil state `pending` while the exact callback is retained.
local function await_teardown_owner(owner, on_teardown_ready)
	local record = _awaited_teardown_owners[owner.key]
	if record.settled then return true end
	if record.pending then return true, "pending" end
	local module = package.loaded["ai.ui.menu"]
	if module == nil then
		record.settled = true
		return true
	end
	if type(module[owner.method]) ~= "function" then
		Logger.error(LOG, "%s teardown refused: %s is unavailable.", owner.label, owner.method)
		return false
	end
	if type(on_teardown_ready) ~= "function" then
		Logger.error(LOG, "%s teardown refused: readiness callback is unavailable.", owner.label)
		return false
	end
	local callback_claimed = false
	record.pending = true
	local function on_settled(settled, detail)
		if callback_claimed then return false end
		callback_claimed = true
		record.pending = false
		record.settled = settled == true
		local callback_ok, callback_error = xpcall(function()
			return on_teardown_ready(settled == true, detail)
		end, debug.traceback)
		if not callback_ok then
			Logger.error(LOG, "%s teardown readiness callback failed: %s.",
				owner.label, tostring(callback_error))
		end
		return callback_ok and settled == true
	end

	local stop_ok, accepted_or_error = xpcall(function()
		return module[owner.method](on_settled)
	end, debug.traceback)
	-- Exact synchronous completion outranks a later native return or throw;
	-- the coordinator observed the callback and owns the authorized retry
	if callback_claimed then return true, "pending" end
	if not stop_ok or accepted_or_error ~= true then
		record.pending = false
		Logger.error(LOG, "%s teardown stop was refused: %s.", owner.label, tostring(accepted_or_error))
		return false
	end
	Logger.debug(LOG, "%s teardown is awaiting exact task completion.", owner.label)
	return true, "pending"
end

--- Releases every Lua-owned resource. This function never owns Karabiner's
--- shared processes; controlled callers invoke it only after the exact token
--- fence. The native shutdown callback intentionally does not call it because
--- its asynchronous fence cannot be awaited safely.
--- @param termination_kind string|nil `reload` or `exit` for diagnostics.
--- @param on_teardown_ready function|nil Retained by an asynchronous owner.
--- @return boolean accepted
--- @return string|nil state `pending` while an exact callback is retained.
local function teardown_all_resources(termination_kind, on_teardown_ready)
	if not _local_teardown_started then
		_local_teardown_started = true
		Logger.info(LOG, "Hammerspoon local teardown started (%s).", tostring(termination_kind or "shutdown"))
	end

	-- Quitting leaves the keyboard on the pause layout. Applied first, while every
	-- owner is still live, and awaited: an asynchronous switch would otherwise be
	-- collected with the process before it selects the input source.
	local layout_accepted, layout_state = quit_layout_step.run(termination_kind, on_teardown_ready)
	if layout_state == "pending" then return layout_accepted, layout_state end

	-- The MLX task completion is asynchronous after terminate() accepts SIGTERM,
	-- and the owned Ollama daemon retires only on its native RETIRED receipt after
	-- stdin EOF. Keep every remaining local owner alive until each exact callback
	-- settles, then let the coordinator retry this stateful pass. Without the
	-- Ollama wait, the helper step refused on every reload while the daemon ran
	-- (field run 2026-10-31: both reloads failed their teardown).
	for _, owner in ipairs({
		{ key = "mlx", label = "MLX", method = "stop_mlx_server" },
		{ key = "ollama", label = "Owned Ollama", method = "retire_owned_ollama" },
	}) do
		local accepted, state = await_teardown_owner(owner, on_teardown_ready)
		if accepted ~= true or state == "pending" then return accepted, state end
	end

	local physical_accepted, physical_state = settle_loaded_physical_owner(on_teardown_ready)
	if physical_accepted ~= true or physical_state == "pending" then
		return physical_accepted, physical_state
	end

	local steps = {
		{
			name = "boot-ready-setting",
			run = function() return Storage.set(HS_BOOT_READY_SETTING_KEY, false) end,
		},
		{
			name = "launcher-guard",
			run = function()
				if not LauncherGuard then return true end
				if type(LauncherGuard.stop) ~= "function" then error("LauncherGuard.stop is unavailable") end
				return LauncherGuard.stop()
			end,
		},
		{
			name = "karabiner-local",
			run = function()
				if not karabiner then return true end
				if type(karabiner.teardown_local) ~= "function" then
					error("platform.remap.teardown_local is unavailable")
				end
				return karabiner.teardown_local()
			end,
		},
		{
			name = "keymap",
			run = function()
				if type(keymap) ~= "table" then return true end
				if type(keymap.stop) ~= "function" then error("keymap.stop is unavailable") end
				return keymap.stop(true)
			end,
		},
		{
			name = "gestures",
			run = function()
				if type(gestures) ~= "table" then return true end
				if type(gestures.stop) ~= "function" then error("gestures.stop is unavailable") end
				return gestures.stop()
			end,
		},
		{
			name = "shortcuts",
			run = function()
				if type(shortcuts) ~= "table" then return true end
				if type(shortcuts.stop) ~= "function" then error("shortcuts.stop is unavailable") end
				return shortcuts.stop()
			end,
		},
		{
			name = "gesture-overrides",
			run = function()
				if type(gestures) ~= "table" then return true end
				if type(gestures.restore_all_overrides) ~= "function" then
					error("gestures.restore_all_overrides is unavailable")
				end
				return gestures.restore_all_overrides()
			end,
		},
		{
			name = "keystats",
			run = function()
				local module = package.loaded["metrics.engine"]
				if module == nil then return true end
				if type(module) ~= "table" or type(module.shutdown) ~= "function" then
					error("modules.keystats.shutdown is unavailable")
				end
				return module.shutdown()
			end,
		},
		{
			name = "vscode-bridge",
			run = function()
				local module = package.loaded["core.network.engine.vscode_bridge"]
				if module == nil then return true end
				if type(module) ~= "table" or type(module.stop_server) ~= "function" then
					error("infra.vscode_bridge.stop_server is unavailable")
				end
				return module.stop_server()
			end,
		},
		{
			name = "llm-helper-processes",
			run = function()
				local module = package.loaded["ai.ui.menu"]
				if module == nil then return true end
				if type(module.terminate_helper_processes) ~= "function" then
					error("terminate_helper_processes is unavailable")
				end
				return module.terminate_helper_processes()
			end,
		},
	}
	if termination_kind == "exit" then
		steps[#steps + 1] = {
			name = "orphan-mlx-server",
			run = function()
				local module = package.loaded["ai.ui.menu"]
				if module == nil then return true end
				if type(module.terminate_orphan_mlx_server) ~= "function" then
					error("terminate_orphan_mlx_server is unavailable")
				end
				return module.terminate_orphan_mlx_server()
			end,
		}
	end
	if type(_G.script_watchers) == "table" then
		for index, watcher in ipairs(_G.script_watchers) do
			local captured = watcher
			steps[#steps + 1] = {
				name = "script-watcher-" .. tostring(index),
				run = function() return captured:stop() end,
			}
		end
	end
	for _, owner in ipairs({
		{ name = "report-shortcut", module = "diagnostics.ui.report_shortcut" },
		{ name = "clipboard-history", module = "clipboard.engine.history_owner" },
		{ name = "driver-control", module = "core.lifecycle.engine.driver_control" },
	}) do
		steps[#steps + 1] = { name = owner.name, run = function()
			local module = package.loaded[owner.module]
			return module == nil or module.stop()
		end }
	end
	steps[#steps + 1] = {
		name = "field-run",
		run = function()
			local module = package.loaded["diagnostics.engine.field_run.field_run"]
			if module == nil then return true end
			-- A run this teardown cuts short is closed with what cut it short
			return module.stop({ kind = TerminationCoordinator.pending_kind(),
				reason = TerminationCoordinator.pending_reason() })
		end,
	}
	steps[#steps + 1] = {
		name = "menu-watchers",
		run = function()
			local module = package.loaded["menu.ui"]
			if module == nil then return true end
			if type(module) ~= "table" or type(module.stop_watchers) ~= "function" then
				error("ui.menu.stop_watchers is unavailable")
			end
			return module.stop_watchers()
		end,
	}
	steps[#steps + 1] = {
		name = "logger-drain-announcement",
		run = function()
			-- This is intentionally the final Lua-produced completion line. The
			-- asynchronous finalizer below cannot stop its socket until the native
			-- worker has acknowledged this record and every earlier teardown line.
			Logger.info(LOG, "Hammerspoon local owners stopped; draining acknowledged diagnostics.")
			return true
		end,
	}
	-- Each step names itself in the reload breadcrumb before it runs, so a step
	-- that loses the app is the trail's last line, and names a refusal after it:
	-- the logged refusal is queued and was lost with both 2026-10-31 reloads.
	for _, step in ipairs(steps) do
		local run, stage = step.run, "step_" .. step.name
		step.run = function()
			-- A diagnostic never fails a step, even before its owner is wired
			pcall(function() return ReloadBreadcrumb.record(termination_kind, stage) end)
			local results = table.pack(xpcall(run, debug.traceback))
			if results[1] ~= true or results[2] == false then
				pcall(function() return ReloadBreadcrumb.record(termination_kind, "failed_" .. stage) end)
			end
			if results[1] ~= true then error(results[2], 0) end
			return table.unpack(results, 2, results.n)
		end
	end
	-- The logger pump is intentionally NOT finalized here. The coordinator first
	-- asks its native worker to ACK this final announcement and every earlier
	-- teardown record; only that asynchronous completion may call
	-- finalize_teardown_resources() below.
	local completed = TeardownTransaction.run(_local_teardown_state, steps)
	if completed == false then
		Logger.error(LOG, "Hammerspoon local teardown remains incomplete and retryable.")
	end
	return completed
end

--- Settles scheduler capabilities after the native drain callback, then closes
--- the logger socket. The logger remains logically active during cancelAll so a
--- refusing timer cannot resurrect the synchronous legacy sink; the coordinator
--- exits non-zero on either refusal because no local-owner rollback remains.
--- @return boolean completed
local function finalize_teardown_resources()
	if TimerScheduler.cancelAll() ~= true then return false end
	if Logger.stop_async_sink() ~= true then return false end
	_controlled_terminal_finalized = true
	return true
end

-- Armed HERE, not at the end of boot. This callback is an unawaitable native
-- shutdown backstop, so it must keep every F17 consumer alive and return quickly.
-- Controlled menu/script reload and quit use TerminationCoordinator and perform
-- the retryable local teardown only after STOPPED. Native SIGTERM instead closes
-- the process promptly; the worker's stdin EOF is then the authoritative fence.
local function shutdown_all_resources()
	-- The installed-source native owner is process-global and outlives this VM:
	-- ask for its final retirement on every exit path, controlled or not, so the
	-- next VM's capture does not wait on it (field report 2026-12-09). A native
	-- request that logs nothing, so it may run before the inert early return.
	local installed_source = rawget(package.loaded, "layouts.adapters.installed_physical_source")
	if type(installed_source) == "table" and type(installed_source.shutdown_all) == "function" then
		pcall(installed_source.shutdown_all)
	end
	-- A controlled reload has already fenced the lease, stopped every local owner,
	-- drained the exact native log queue and closed its socket. This callback must
	-- be strictly inert: any Logger call here would reopen the synchronous sink.
	if _controlled_terminal_finalized then return end
	Logger.info(LOG, "Hammerspoon is shutting down — requesting exact lease revocation first.")
	-- Revoke this Lua generation's exact lease on EVERY shutdown, including a
	-- reload. Each reload receives a distinct token, so leaving the old token live
	-- until the next boot succeeds would keep stale rules active if that boot fails.
	-- hs.shutdownCallback cannot wait for asynchronous work, so this is a
	-- fire-and-forget request. Do not dismantle ScriptControl or run synchronous
	-- process cleanup here: both would create a missing-output window before the
	-- guardian sees EOF. Controlled paths already completed their local teardown.
	local is_reload = false
	pcall(function() is_reload = reload_guard.is_reloading() == true end)
	local lease_reason = is_reload and "hammerspoon_reload" or "hammerspoon_quit"
	-- Quitting the launcher or Hammerspoon outside the menu is a Quit too: a
	-- release swap waiting for this boot keeps the update (updater/engine/boot_ready.lua).
	if not is_reload then
		local reported, report_err = pcall(function()
			return require("updater.engine.boot_ready").report_quit("hammerspoon_quit")
		end)
		if not reported then
			Logger.error(LOG, "The release swap could not be told of the quit: %s", tostring(report_err))
		end
	end
	local accepted = request_exact_lease_revoke(lease_reason, function(fenced, detail)
		if fenced then
			Logger.info(LOG, "Shutdown exact app lease fence completed: %s", tostring(detail))
		else
			Logger.error(LOG, "Shutdown exact app lease fence failed: %s", tostring(detail))
		end
	end)
	if not accepted then
		Logger.error(LOG, "Shutdown could not request the exact app lease fence; native EOF remains armed.")
	end
	Logger.info(LOG, "Native shutdown handoff complete; local consumers stay live until process exit.")
end

hs.shutdownCallback = shutdown_all_resources

-- Activity Monitor can SIGKILL the visible Swift launcher, bypassing Cocoa's
-- applicationWillTerminate hook and leaving its embedded Hammerspoon child
-- alive. Arm the exact-PID launcher guard only AFTER the complete shutdown
-- callback exists. Its bounded emergency path either completes the controlled
-- fence/teardown or exits to hand revocation to native stdin EOF. Direct
-- module tests may omit the launcher PID, but root boot already required the
-- complete native authority above and cannot reach this point without it.
local _runtime_emergency_exit_requested = false
local RUNTIME_FAILURE_EXIT_DEADLINE_SEC = 0.25
local RUNTIME_FAILURE_EXIT_CODE = 70

local function managed_launcher_expected()
	local ok, raw_pid = pcall(os.getenv, "ERGOPTI_LAUNCHER_PID")
	return ok and type(raw_pid) == "string" and raw_pid ~= ""
end

local function emergency_exit_after_runtime_failure(owner, reason, message_key)
	if _runtime_emergency_exit_requested then return end
	_runtime_emergency_exit_requested = true
	local exact_owner = tostring(owner or "runtime_dependency")
	local exact_reason = tostring(reason or "unknown_failure")
	Logger.error(LOG,
		"ErgoptiPlus runtime dependency failed (%s: %s) — shutting down embedded Hammerspoon.",
		exact_owner, exact_reason)
	-- Every path below ends in os.exit(), which Hammerspoon reports as status 0
	-- and which discards Logger lines still queued for the native worker. Make
	-- the cause durable and hand it to the launcher's modal alert first. No
	-- local modal here: input owners may be armed, and a blocking dialog would
	-- delay the bounded exit that lets the guardian revoke the exact lease.
	-- A failure after boot completed stopped a running app: it is reported as a
	-- runtime stop naming the component and today's logs, never as "could not
	-- start". Before that, the generic post-onboarding owner names the boot
	-- stage that was running.
	local report_kind, report_stage, default_message_key = BootFatal.presentation(
		exact_owner, Boot.is_complete(), Boot.current_stage())
	local report_message = i18n.get(message_key or default_message_key)
	if report_kind == BootFatal.KIND_RUNTIME then
		BootFatal.report_runtime(report_stage, exact_reason, report_message,
			{ Logger.today_log_path(), Logger.today_errors_path() })
	else
		BootFatal.report(report_stage, exact_reason, report_message)
	end

	-- Arm the deadline BEFORE starting a request that may never settle. If exact
	-- STOPPED arrives in time, the normal coordinator fences, tears down, and exits.
	-- Otherwise process exit closes the native worker's stdin and the independent
	-- guardian revokes this exact token. Never stop F17 consumers before either
	-- fence: doing so would create missing Enter/Backspace/Escape output.
	local accepted = EmergencyExit.request({
		reason = "runtime_failure_" .. exact_owner .. "_" .. exact_reason,
		deadline_seconds = RUNTIME_FAILURE_EXIT_DEADLINE_SEC,
		exit_code = RUNTIME_FAILURE_EXIT_CODE,
		schedule = function(delay, callback)
			return hs.timer.doAfter(delay, callback)
		end,
		request_exit = function(exit_reason, exit_code, on_aborted)
			if not _termination_coordinator_ready then return false end
			return TerminationCoordinator.request_exit(exit_reason, exit_code, on_aborted)
		end,
		exit = function(code) return os.exit(code) end,
	})
	if not accepted then
		Logger.error(LOG,
			"Runtime-failure controlled exit was not accepted; native EOF fallback was requested.")
	end
end

local function emergency_exit_after_launcher_loss(reason)
	return emergency_exit_after_runtime_failure("launcher_liveness", reason)
end

do
	local guard_ok, loaded_guard = pcall(require, "core.lifecycle.engine.launcher_guard")
	LauncherGuard = guard_ok and loaded_guard or nil
	if not guard_ok or type(LauncherGuard) ~= "table" or type(LauncherGuard.init) ~= "function" then
		Logger.error(LOG, "Swift launcher liveness guard failed to load — managed launch is fail-closed: %s",
			tostring(loaded_guard))
		if managed_launcher_expected() then
			emergency_exit_after_launcher_loss("launcher_guard_unavailable")
		end
	else
		local init_ok, started_or_err = xpcall(function()
			return LauncherGuard.init(emergency_exit_after_launcher_loss)
		end, debug.traceback)
		if not init_ok then
			Logger.error(LOG, "Swift launcher liveness guard initialization threw: %s",
				tostring(started_or_err))
			if managed_launcher_expected() then
				emergency_exit_after_launcher_loss("launcher_guard_init_failed")
			end
		elseif started_or_err ~= true and managed_launcher_expected() then
			emergency_exit_after_launcher_loss("launcher_guard_init_rejected")
		end
	end
end

-- Now safe to load modules that depend on config_dir
-- The native map is immutable for this VM; every key event supplies its own
-- model identifier. Behind Karabiner that model does not decide the ISO pair:
-- the virtual keyboard form the bridge deploys does (registered below).
require("platform.input.keyboard_geometry").initialize()
local file_system        = require("core.fs.adapters.file_system")
-- Guarded: platform.remap reaches keyboard/engine/runtime/defaults.lua, whose
-- top-level body calls load_sections() and require_section() and raises from both.
-- This require sits above the menubar, the panic-button eventtap and every other
-- line of boot, so a missing or truncated tap_hold defaults.toml used to cost the
-- whole session rather than one feature.
local ok_karabiner
ok_karabiner, karabiner = pcall(require, "keyboard.engine")
if not ok_karabiner then
	Logger.error(LOG, "keyboard.engine failed to load: %s — the Karabiner bridge is "
		.. "disabled for this session; everything else continues.", tostring(karabiner))
	karabiner = nil
else
	local bridge = karabiner
	require("platform.input.keyboard_geometry").set_virtual_form_source(function()
		return bridge.virtual_keyboard_form()
	end)
end
local menu               = require("menu.ui")
local mlx_deps_checker    = require("ai.engine.local_servers.mlx_deps_checker")
local ollama_deps_checker = require("ai.engine.ollama.deps_checker")
local backend_detector    = require("ai.engine.api.backend_detector")
local ErrorDialog         = require("diagnostics.ui.error_dialog")
local ui_restore         = require("menu.engine.ui_restore")

do
	local init_ok, initialized_or_err = xpcall(function()
		return TerminationCoordinator.init({
			capture_publication_admission = function()
				return require("hotstrings.engine.catalogue.config").capture_terminal_admission()
			end,
			request_lease = request_exact_lease_revoke,
			drain_input = function(callback)
				return SyntheticInput.when_idle(callback)
			end,
			teardown = teardown_all_resources,
			begin_drain = Logger.begin_async_sink_shutdown,
			finalize_teardown = finalize_teardown_resources,
			reload = function(...) return _native_hs_reload(...) end,
			exit = function(code) return os.exit(code) end,
			fatal_exit = function(code) return os.exit(code) end,
			fatal_exit_code = RUNTIME_FAILURE_EXIT_CODE,
			-- A raw hs.timer, not TimerScheduler: finalize_teardown_resources cancels
			-- every scheduler-owned timer, and the user-quit watchdog must outlive it.
			schedule = function(delay, callback)
				return hs.timer.doAfter(delay, callback)
			end,
			user_exit_deadline_seconds = require("core.timing.engine.timings").sec("ui", "user_quit_deadline_ms"),
			reload_deadline_seconds = require("core.timing.engine.timings").sec("ui", "reload_deadline_ms"),
			record_stage = ReloadBreadcrumb.record,
			report_update_quit = function(reason)
				return require("updater.engine.boot_ready").report_quit(reason)
			end,
			capture_pause = type(shortcuts) == "table" and shortcuts.is_pause_wanted or nil,
			mark_reload = function(paused)
				pause_handoff.publish(paused, paused and shortcuts.pause_chords_text() or nil)
				reload_guard.mark_started(TimerScheduler.now() * 1000)
				reload_guard.mark_reload()
				return reload_guard.is_reloading() == true
			end,
			clear_reload = function()
				pause_handoff.retract()
				reload_guard.clear_silent()
				return reload_guard.is_reloading() == false
			end,
		})
	end, debug.traceback)
	_termination_coordinator_ready = init_ok and initialized_or_err == true
	if not _termination_coordinator_ready then
		Logger.error(LOG,
			"Controlled termination coordinator unavailable (%s) — Karabiner remapping is disabled for this session.",
			tostring(initialized_or_err))
		karabiner = nil
	end
end

-- A quit the launcher receives from outside (Sparkle's relaunch, a logout,
-- osascript) runs the same controlled exit as the menu's Quit (MLC-002).
if LauncherGuard and type(LauncherGuard.watch_quit_request) == "function" then
	local registered, detail = LauncherGuard.watch_quit_request(function()
		return TerminationCoordinator.request_user_exit("launcher_quit")
	end)
	if registered ~= true then
		Logger.error(LOG, "Launcher quit requests are not handled: %s.", tostring(detail))
	end
end

-- The transport may discover queue exhaustion, repeated ACK loss, or a native
-- NACK only after boot. Route every such failure through the same bounded exact
-- lease fence used for launcher loss; an unresponsive coordinator still reaches
-- os.exit(), whose stdin EOF lets the independent lease guardian revoke only
-- the exact ErgoptiPlus token-scoped variables and rules. No stock Karabiner
-- process belongs to ErgoptiPlus or may be signalled by this path.
do
	local handler_ok, handler_err = Logger.set_async_sink_failure_handler(function(detail)
		emergency_exit_after_runtime_failure("native_logger", detail)
	end)
	if handler_ok ~= true then
		emergency_exit_after_runtime_failure("native_logger_handler", handler_err)
	end
end

-- Wire Logger.error → the error window (diagnostics/ui), so an ERROR reaches
-- the user without any module calling it directly: the shared policy decides
-- which ERROR opens it, and it opens later, on a timer, without the keyboard.
-- It replaces the system notification every ERROR used to raise. Registered
-- here, once the modules it reads are loaded, to keep the logger dependency-free.
ErrorDialog.init()
Logger.set_error_notification_handler(function(module_name, message, template)
	return ErrorDialog.on_error(module_name, template, message)
end)
Boot.mark("Config-dependent module requires")
Boot.stage("Config schema migration")

-- Version config.toml before anything reads or writes it: the first-run
-- wizard, config_overrides, Preferences.load and every menu save below see the
-- migrated file, and a file the wizard creates carries this build's version. A
-- file this build cannot version (a newer schema, a failed migration) stays
-- untouched and every write to it is refused for the session
-- (common/settings/engine/migration/migrate.lua, docs/adr/009-config-versioning.md).
do
	local ConfigMigrate = require("settings.engine.migration.migrate")
	require("core.text.engine.toml_codec.writer").set_sparse_defaults(
		config_paths.get("ConfigTomlPath"), require("menu.engine.manifest_reader"))
	require("core.text.engine.toml_codec.writer").set_case_twin_reporter(function(message)
		local sent, notice_error = require("core.ui.engine.notifications").notify(i18n.get("paths_editor.save_failed_title"), message, "error")
		if not sent then error(tostring(notice_error)) end
	end)
	local catalogue_ok, action_catalogue = pcall(require, "_generated.action_catalogue")
	local context, context_error
	if catalogue_ok then
		context, context_error = ConfigMigrate.load_context(
			require("core.fs.engine.paths").shared("shortcuts/data/actions/modifier_chords.json"), action_catalogue, file_system)
	else
		context_error = "the generated action catalogue could not be loaded: " .. tostring(action_catalogue)
	end
	-- The tap-hold rows of the manifest live in config.toml since its v22 step,
	-- which moves them out of tap_hold.toml. An old config_karabiner.toml is
	-- carried over into tap_hold.toml first, so a 1.0.9 configuration moves in
	-- this one boot (common/tap_hold/data/migrations.toml [legacy_imports.hs]).
	local tap_hold_path = config_paths.get("TapHoldConfigPath")
	-- keyboard/engine/runtime/config.lua reads the rows from the config.toml beside it.
	local TapHoldFile = require("tap_hold.engine.file")
	if TapHoldFile.config_toml_path_for(tap_hold_path) ~= config_paths.get("ConfigTomlPath") then
		Logger.error(LOG, "tap_hold.toml '%s' is not beside config.toml '%s': the remap settings cannot find their rows.",
			tap_hold_path, config_paths.get("ConfigTomlPath"))
	end
	local imported, import_outcome = TapHoldFile.import_legacy(tap_hold_path, file_system)
	if not imported then
		Logger.error(LOG, "The old remap settings could not be carried over before the config migration (%s).",
			tostring(import_outcome))
	end
	-- The registry's typed parse cache skips its 30 ms decode on an unchanged
	-- build; validation still runs on a hit (settings/engine/registry_cache.lua).
	local RegistryCache = require("settings.engine.registry_cache")
	local home = os.getenv("HOME")
	local registry_loader = nil
	if type(home) == "string" and home ~= "" then
		RegistryCache.init({ cache_path = home .. "/" .. require("core.fs.engine.app_dirs").macos.cache_relative
			.. "/config_registry/migrations.cache" })
		registry_loader = RegistryCache.load_registry
	else
		Logger.warn(LOG, "HOME is unset: the migration registry is parsed without its cache.")
	end
	local migration = ConfigMigrate.boot({
		context       = context,
		context_error = context_error,
		path          = config_paths.get("ConfigTomlPath"),
		driver        = "hs",
		registry_path = require("core.fs.engine.paths").shared(ConfigMigrate.REGISTRY_PATH),
		registry_loader = registry_loader,
		file_adapter  = file_system,
		companions    = { [require("tap_hold.engine.shared_file").FILE_NAME] = tap_hold_path },
	})
	-- A file saved by a newer build stays untouched and read-only for the
	-- session: say so, or every change the user makes silently fails to stick.
	local notice = ConfigMigrate.read_only_notice_key(migration)
	if notice then
		local sent, notice_error = require("core.ui.engine.notifications").notify(i18n.get(notice), nil, "warning")
		if not sent then
			Logger.error(LOG, "The newer-configuration notice was not shown: %s.", tostring(notice_error))
		end
	end
end
Boot.mark("Config schema migration")
Boot.stage("First-launch guard (onboarding check)")

-- Global uncaught-error handler: offer the user an opt-in crash report.
-- Hammerspoon surfaces unhandled errors via hs.crash.crashLog, but there is no
-- official OnError hook; we register a message watcher on the HS console to
-- catch errors bubbled up from coroutines and timers.
-- The simplest cross-version approach is to wrap the protected-call pattern in
-- every timer/callback, but we also expose a direct entry point here so any
-- module can call it after a pcall failure it cannot recover from.
_G.ergopti_report_crash = function(err, ctx)
	-- Surface a failure WITHIN the reporter loudly instead of swallowing it — a
	-- crash-while-reporting-a-crash used to vanish with no trace.
	local ok, perr = pcall(function()
		local report = crash_reporter.report(err, ctx)
		crash_reporter.prompt_user(report)
	end)
	if not ok then
		Logger.error(LOG, "Crash reporter itself failed: %s.", tostring(perr))
	end
end





-- First-launch guard — before anything starts, bail if there is no config.toml.
-- The onboarding wizard writes the file then calls hs.reload(), so the full boot
-- must not run. Checked here, before Section 1 pre-start, so gestures and
-- shortcuts are never armed during the wizard (they default enabled=true which
-- would fire touch callbacks and synthetic keys before the user consented).
do
	local ok_ob, onboarding_mod = pcall(require, "onboarding.ui")
	if not ok_ob or type(onboarding_mod) ~= "table" then
		Logger.error(LOG, "onboarding.ui failed to load (%s) — first-launch guard cannot run; aborting boot to avoid arming input modules without consent.", tostring(onboarding_mod))
		emergency_exit_after_runtime_failure("onboarding", "module_load_failed")
		return
	end
	local cfg_path = config_paths.get("ConfigTomlPath")
	if onboarding_mod.should_run(cfg_path) then
		boot_note("config.toml is absent at %s: opening the first-run wizard; the full boot follows it.",
			tostring(cfg_path))
		onboarding_mod.run(cfg_path)
		-- The boot now waits for the user: a release swap keeps this build.
		require("updater.engine.boot_ready").report("onboarding")
		Boot.mark("First-launch guard (onboarding check)")
		return
	end
	boot_note("config.toml is present at %s: the full boot continues.", tostring(cfg_path))
end
Boot.mark("First-launch guard (onboarding check)")





-- ===================================
-- ===================================
-- ======= 1/ Module Pre-start =======
-- ===================================
-- ===================================

local ACCESSIBILITY_RESET_STORAGE_KEY = "accessibility_reset_install_v1"

--- The install the Accessibility wait remembers its one stale-entry reset by:
--- the launcher's version and the device and inode of its executable, which a
--- reinstall or rebuild changes and a reload or relaunch keeps.
--- @return string|nil identity Nil when the launcher exported no identity.
--- @return string|nil detail Exact reason when identity is nil.
local function accessibility_install_identity()
	local parts = {}
	for _, name in ipairs({ "ERGOPTI_LAUNCHER_VERSION", "ERGOPTI_LAUNCHER_DEVICE", "ERGOPTI_LAUNCHER_INODE" }) do
		local value = os.getenv(name)
		if type(value) ~= "string" or value == "" then return nil, name .. " is not exported" end
		parts[#parts + 1] = value
	end
	return table.concat(parts, ":")
end

--- Calls on_reopen each time the user opens ErgoptiPlus again during the wait.
--- The launcher has no window: opening the app again is what a user who closed
--- the steps tries first. A refusal only costs that shortcut.
--- @param on_reopen function Called on each reopen.
--- @return function|nil stop Stops watching; nil when refused.
--- @return string|nil detail Exact refusal when stop is nil.
local function watch_launcher_reopen(on_reopen)
	local ok, stop, detail = xpcall(function()
		if LauncherGuard == nil then return nil, "the launcher guard is not loaded" end
		return LauncherGuard.watch_activation(on_reopen)
	end, debug.traceback)
	if not ok then return nil, tostring(stop) end
	return stop, detail
end

-- Pre-start the keyboard input owners so they are active before menu.lua reads
-- saved prefs. Menu.lua will honor saved state and pause/resume them as needed.
-- Both share one transaction because continuing after a refused start leaves a
-- half-functional keyboard while the boot log still claims success. Gestures is
-- deliberately absent: its native runtime (touch watchers, primer tap, health
-- check) exists only while the feature is ON, so the menu's preference sync
-- acquires it through gestures.enable_all() and a saved OFF never arms it.
-- Script control (the AltGr+Enter/Backspace/Escape panic-button eventtap) is
-- armed as early as its real dependencies allow. M.start() only stores the
-- keymap/shortcuts/gestures/karabiner module TABLES for later pause/resume
-- dispatch and creates its own eventtap — it does not call into any of their
-- own start-up entry points, so it has no technical dependency on the keymap
-- engine, the Karabiner bridge, or the LLM/TOML boot steps below. Moved here
-- (right after the shortcuts pre-start) so the user's one boot-time recourse
-- exists for the entire remainder of a slow boot, instead of only after MLX
-- cleanup, LLM bootstrap, TOML loading and the keymap engine startup have all
-- completed (F-MED-19).
-- Set when the renamed app's notice showed in this launch: the permissions
-- assistant then opens as soon as the process is trusted, whatever it read before.
local permissions_assistant_forced = false
local function finish_boot_after_onboarding()
-- The first start after the rename to Ergoptia (1.1.x to 1.2.0) explains, once,
-- why macOS asks for the permissions again before the wait below asks for them.
do
	local Notice = require("onboarding.engine.former_identity_notice")
	local noticed, notice_result = xpcall(Notice.run, debug.traceback, Notice.production_deps())
	if not noticed then Logger.error(LOG, "The renamed app's permission notice failed: %s", tostring(notice_result))
	elseif notice_result == true then permissions_assistant_forced = true end
	local told, told_result = xpcall(Notice.run_rename_failure, debug.traceback, Notice.production_deps())
	if not told then Logger.error(LOG, "The rename failure notice failed: %s", tostring(told_result)) end
	-- An update that renamed the embedded engine opens the assistant the same way.
	local engine_noticed, engine_result = xpcall(Notice.run_engine_rename, debug.traceback, Notice.production_deps())
	if not engine_noticed then Logger.error(LOG, "The renamed engine's permission notice failed: %s", tostring(engine_result))
	elseif engine_result == true then permissions_assistant_forced = true end
end
Boot.stage("Accessibility permission")
-- macOS runs an event tap only for a process trusted for Accessibility. The boot
-- never waits for the grant: the taps wait at the gate, everything else starts,
-- and the monitor opens the gate with the grant, today or next week, without a
-- restart. It closes it again when the permission is removed while running.
-- Windows and Linux need no such gate: Windows asks no permission for a keyboard
-- hook, and the Linux installer grants the input devices before the first start.
local accessibility_trusted, accessibility_err = AccessibilityPermission.is_trusted()
if accessibility_trusted == nil then
	emergency_exit_after_runtime_failure("accessibility",
		"Accessibility state query failed: " .. tostring(accessibility_err),
		"startup.accessibility_required")
	return
end

--- Bounds the Accessibility calls before any input owner runs: a call to a hung
--- application must fail within a second, not hold every event tap for six.
local function bound_accessibility_calls()
	local bounded, bound_err = AccessibilityPermission.bound_messaging_timeout()
	if bounded ~= true then
		Logger.error(LOG, "Accessibility calls stay unbounded (macOS waits up to 6 s per hung application): %s.",
			tostring(bound_err))
	end
end

--- Opens the permissions assistant once per install when another required
--- permission is still missing (a first install, the renamed app, a grant macOS
--- dropped), instead of a feature failing later with a pointer to the docs.
local function offer_missing_permissions()
	local offered, offer_err = xpcall(require("onboarding.ui.permission_dialog.assistant").offer_once, debug.traceback, {
		install_identity = accessibility_install_identity(),
		force = permissions_assistant_forced,
	})
	if not offered then Logger.error(LOG, "The permissions check could not run: %s", tostring(offer_err)) end
end

--- Walks the user through the grant while the app runs. An ad hoc signed build
--- also invalidates the previous grant while System Settings still shows it
--- checked: the wait clears that stale entry once per install, unless another
--- copy signed differently can hold the switch (it then names that copy), and
--- shows macOS's own prompt, the pane and the steps that add Ergoptia.app.
--- @return boolean started
--- @return string|nil detail Exact refusal; the monitor still sees a grant.
local function guide_accessibility_grant()
	local install_identity, identity_err = accessibility_install_identity()
	if install_identity == nil then return false, "no install identity: " .. tostring(identity_err) end
	return AccessibilityWait.start({
		permission = AccessibilityPermission,
		every = TimerScheduler.every,
		cancel = TimerScheduler.cancel,
		-- The input owners start after the poll callback returns, never inside it.
		defer = function(fn)
			return require("core.timing.engine.deferred_work").after(0, fn, "accessibility_wait.granted")
		end,
		watch_reopen = watch_launcher_reopen,
		-- The steps name the app to add with + at its install path; another copy
		-- signed differently can hold the one switch, so its paths are named too.
		-- A lone copy gets the permissions assistant, floating and unfocused, whose
		-- panel holds the app icon to drag into the list; it stays open after the
		-- grant to walk the next permissions. Other copies keep the steps naming them.
		show_guide = function(copies)
			if #copies == 0 then
				local Assistant = require("onboarding.ui.permission_dialog.assistant")
				if Assistant.open({ focus = "accessibility", start = "guide", floating = true }) then
					return function()
						if AccessibilityPermission.is_trusted() ~= true then Assistant.close() end
					end
				end
				Logger.error(LOG, "The permissions assistant did not open; showing the Accessibility steps instead.")
			end
			return require("onboarding.ui.permission_dialog").guide_accessibility(AccessibilityPermission, copies)
		end,
		install_identity = install_identity,
		reset_memory = {
			get = function() return Storage.get(ACCESSIBILITY_RESET_STORAGE_KEY) end,
			set = function(identity) return Storage.set(ACCESSIBILITY_RESET_STORAGE_KEY, identity) end,
		},
		on_trusted = AccessibilityMonitor.check,
	})
end

if accessibility_trusted then
	Logger.info(LOG, "Accessibility permission is granted; arming input owners.")
	bound_accessibility_calls()
	offer_missing_permissions()
else
	Logger.warn(LOG, "Accessibility permission is missing; everything but the event taps starts now.")
	local guided, guide_err = guide_accessibility_grant()
	if guided ~= true then
		Logger.error(LOG, "The Accessibility steps could not be shown: %s.", tostring(guide_err))
	end
end
local monitored, monitor_err = AccessibilityMonitor.start({
	permission = AccessibilityPermission,
	gate = EventTapGate,
	every = TimerScheduler.every,
	poll_seconds = AccessibilityWait.POLL_SECONDS,
	-- While the stale entry is being reset, a grant can still be revoked.
	may_open = function() return not AccessibilityWait.is_waiting() end,
	before_open = bound_accessibility_calls,
	after_open = offer_missing_permissions,
	after_removal = function()
		require("core.ui.engine.notifications").notify(
			i18n.get("startup.permission_missing", i18n.get("permission_assistant.accessibility.name")),
			i18n.get("menu.accessibility.waiting"), "warning")
	end,
})
-- The menu's first row brings the steps back: the running wait's, else the
-- assistant (the permission was removed while the app ran).
require("menu.ui.builder.accessibility_rows").set_steps(function()
	return AccessibilityWait.ask_again() or require("onboarding.ui.permission_dialog.assistant").open({
		focus = "accessibility", start = "guide", floating = true })
end)
if monitored ~= true then
	Logger.error(LOG, "The Accessibility permission is not followed: %s.", tostring(monitor_err))
end
Boot.mark("Accessibility permission")
Boot.stage("Shortcuts pre-start")

-- Before the script-control tap, the menu and the Karabiner rules read any chord.
local chords_held_ok, chords_held_err = pcall(pause_handoff.hold_chords, shortcuts)
if not chords_held_ok then Logger.error(LOG, "The script chords of the pause could not be held: %s.", tostring(chords_held_err)) end

local prestart_committed = StartupTransaction.run({
	{
		name = "shortcuts",
		start = function()
			Logger.debug(LOG, "Starting shortcuts module…")
			return shortcuts.start()
		end,
		stop = shortcuts.pause_bindings,
	},
	{
		name = "script_control",
		start = function()
			Boot.mark("Shortcuts pre-start")
			Boot.stage("Script control engine started (panic-button eventtap)")
			Logger.debug(LOG, "Starting script control engine…")
			return shortcuts.start_script_control(keymap, shortcuts, gestures, karabiner)
		end,
		stop = shortcuts.stop_script_control,
	},
})
if prestart_committed ~= true then
	error("input subsystem pre-start did not commit")
end
Logger.info(LOG, "Main modules initialized successfully.")
boot_note(EventTapGate.is_open() and "First eventtap armed: the script-control panic-button tap is enabled."
	or "The script-control panic-button tap waits for the Accessibility permission.")
Boot.mark("Script control engine started (panic-button eventtap)")
Boot.stage("MLX server cleanup started asynchronously")

-- Register both backend-local dependency owners before any menu or boot caller
-- can admit bootstrap work. Each checker retains only its own timers/tasks.
if mlx_deps_checker.configure_pause_owner(shortcuts) ~= true
	or ollama_deps_checker.configure_pause_owner(shortcuts) ~= true then
	error("dependency bootstrap pause-owner registration did not commit")
end

-- Overrides applied FIRST. config.toml's [script] layer writes into hs.settings,
-- and the llm.enabled read below sits beside it: the two readers of one
-- setting must not sit on opposite sides of the layer that populates it.
local config_overrides = require("settings.engine.overrides")
config_overrides.apply(config_paths.get("ConfigTomlPath"))

-- The boot's one answer to "is the AI on": the native value, else config.toml,
-- else the shipped default. The MLX port cleanup (lsof + curl) only serves the
-- AI warmup, so it reads this same value. It used to read the native value
-- alone: a config.toml that turned the AI on, with no native value yet, started
-- the AI bootstrap and skipped the cleanup.
local Preferences = require("settings.engine.preferences.preferences")
local ok_core_llm, core_llm = pcall(require, "ai.engine")
local boot_saved_prefs = Preferences.load(config_paths.get("ConfigTomlPath"))
local boot_llm_enabled = config_overrides.read_native_value(require("settings.engine.keys").KEY.LLM_ENABLED)
if boot_llm_enabled == nil then
	if type(boot_saved_prefs.llm_enabled) == "boolean" then
		boot_llm_enabled = boot_saved_prefs.llm_enabled
	elseif ok_core_llm and type(core_llm) == "table"
		and type(core_llm.DEFAULT_STATE) == "table" then
		boot_llm_enabled = (core_llm.DEFAULT_STATE.llm_enabled == true)
	else
		boot_llm_enabled = false
	end
end

local mlx_cleanup_enabled = boot_llm_enabled == true
local mlx_cleanup_settled = not mlx_cleanup_enabled
local pending_llm_bootstrap = nil

local function settle_mlx_cleanup(cleanup_success)
	if mlx_cleanup_settled then
		Logger.warn(LOG, "Ignoring duplicate MLX boot cleanup settlement.")
		return
	end
	mlx_cleanup_settled = true
	if cleanup_success ~= true then
		Logger.warn(LOG, "MLX boot cleanup did not complete successfully; port state remains unverified.")
	end
	local pending = pending_llm_bootstrap
	pending_llm_bootstrap = nil
	if pending then Logger.callback(LOG, "Deferred LLM bootstrap", pending) end
end

-- Hammerspoon does not always reap children on quit/reload, so a fresh boot can
-- find leftover mlx_lm.server processes from previous sessions. When SEVERAL still
-- listen on the same port, the kernel load-balances /v1/models between them via
-- SO_REUSEPORT, returns a different model ID each call, and breaks endpoint
-- discovery permanently — those MUST be nuked. But a SINGLE healthy survivor is
-- gold: its weights are already resident in GPU memory, so sparing it lets
-- start_server's cross-session adoption reuse it and the backend is ready in
-- seconds instead of a 45-90 s cold reload. Killing it unconditionally (the old
-- behaviour) is exactly what made every boot/reload pay a cold start.
--
-- The MLX port is the single source of truth from api_mlx (common/ai/data/mlx_server.json).
-- Decision is spare-all-or-nuke-all: under SO_REUSEPORT the listening PID is
-- unreliable to single out (bash wrapper vs Python child — see api_mlx.lua), so we
-- never pick individual PIDs.
--
-- ShellRunner executes lsof + curl + sleep away from the Hammerspoon run loop.
-- The exact terminal callback opens the bootstrap gate, preserving the required
-- port-settlement ordering without parking input eventtaps (HS-195).
if mlx_cleanup_enabled then
	local cleanup_started = require("ai.engine.bootstrap.boot_cleanup")
		.run_selective_cleanup(settle_mlx_cleanup)
	if cleanup_started ~= true and not mlx_cleanup_settled then
		settle_mlx_cleanup(false)
	end
end -- if mlx_cleanup_enabled
Boot.mark("MLX server cleanup started asynchronously")
Boot.stage("LLM backend bootstrap")

-- Background deps check for the active LLM backend. The detector picks
-- MLX on Apple Silicon (≥ macOS 13) and Ollama everywhere else; a
-- previously user-saved preference always wins. Both checkers are async
-- and silent on the fast path, so a normal reload stays invisible.





-- =========================================
-- =========================================
-- ======= 3/ Config Loading & Setup =======
-- =========================================
-- =========================================

-- Apply optional user overrides from hammerspoon/config.toml on top of
-- hs.settings. The [script] section is an optional "expert" layer the user can
-- edit by hand (log_level). The [features] layer was retired: each declared
-- feature has one canonical leaf, and a leftover [features] table is reported by
-- the unused-key scan. All overrides live in the driver-specific config.
-- (config_overrides.apply already ran in Section 2, before the AI setting the
-- MLX cleanup gate and the LLM bootstrap both read.)

-- Re-apply the log level AFTER overrides. Logger.set_level already ran at boot
-- (above), BEFORE config_overrides — so a [script] log_level override
-- (which config_overrides stores under the canonical "ergopti.log_level" key) would
-- otherwise be written but never consumed. Re-derive and apply it here so the
-- documented expert override actually takes effect on a reload.
do
	local Keys = require("settings.engine.keys")
	local entry = require("menu.engine.manifest_reader").find_entry_by_path(Keys.KEY.SCRIPT_LOG_LEVEL)
	Logger.apply_level_setting(Storage.get(Keys.LEAF.LOG_LEVEL), entry)
end

local function start_llm_bootstrap()
	-- The backend config.toml selects, as the menu applies it: its runtime is
	-- the one to check and to offer, not the Apple-silicon default (#99)
	local active_backend = backend_detector.effective_backend(boot_saved_prefs.llm_backend)
	Logger.info(LOG, "Bootstrapping default LLM backend: %s", active_backend)
	-- Each checker owns its retained zero-delay timer, pause admission, exact
	-- task settlement, and same-epoch replay. A PAUSED caller is rejected and
	-- does not create a new resume intent. The boot check only reuses an
	-- installed runtime: it never downloads, and a remote API backend has no
	-- local runtime to check at all.
	local selected_checker = nil
	if active_backend == backend_detector.BACKEND_MLX then
		selected_checker = mlx_deps_checker
	elseif active_backend == backend_detector.BACKEND_OLLAMA then
		selected_checker = ollama_deps_checker
	end
	if selected_checker then
		local notice_ok, notice_err = xpcall(function()
			return require("ai.ui.menu.runtime_install_offer").notify_if_missing(active_backend)
		end, debug.traceback)
		if not notice_ok then
			Logger.error(LOG, "Missing AI runtime notice failed: %s", tostring(notice_err))
		end
		local schedule_ok, scheduled = xpcall(
			selected_checker.schedule_initial_check, debug.traceback)
		if not schedule_ok or scheduled ~= true then
			Logger.warn(LOG, "Backend dependency bootstrap was not scheduled: %s",
				tostring(scheduled))
		end
	end
	if ok_core_llm and type(core_llm.start_background_network_bootstrap) == "function" then
		core_llm.start_background_network_bootstrap()
	end
end

if boot_llm_enabled then
	if mlx_cleanup_settled then
		Logger.callback(LOG, "LLM bootstrap", start_llm_bootstrap)
	else
		pending_llm_bootstrap = start_llm_bootstrap
		Logger.debug(LOG, "LLM bootstrap is waiting for MLX boot cleanup settlement.")
	end
else
	Logger.info(LOG, "LLM boot disabled at startup — skipping backend bootstrap.")
end

Boot.mark("LLM backend bootstrap")
Boot.stage("TOML discovery + ordering")

local configured_hotstrings_dir = config_paths.get("HotstringsDirPath")
local bundled_hotstrings_dir    = base_dir .. "../common/hotstrings/data/catalogue/"
local hotstrings_dir            = configured_hotstrings_dir

local HOTSTRINGS_EXCLUDED_STEMS = {
	hotstrings_config = true,
	personal_hotstrings = true,
	personal_info = true,
	config = true,
	paths = true,
}

-- Which files in a hotstrings directory are categories at all: the rule Linux
-- applies too. This scan kept its own copy that skipped only "_"-prefixed files,
-- so defaults.toml (the resolver's fallback delays and colours) loaded as an
-- empty group and the common hotstrings menu showed « defaults (0) ».
local HotstringCatalogueFiles = require("hotstrings.engine.catalogue.files")

--- Stem of a hotstring category file, or nil for anything else in the directory.
--- @param fname string File name.
--- @return string|nil
local function hotstring_category_stem(fname)
	if not HotstringCatalogueFiles.is_category_file(fname) then return nil end
	local stem = fname:match("^(.-)%.toml$")
	if not stem or HOTSTRINGS_EXCLUDED_STEMS[stem] then return nil end
	return stem
end

-- Blessed hs.fs.dir wrapper (throw- and state-safe) now lives in infra/fs_dir so
-- the contract is honoured in exactly one place across the driver; see
-- init-fsdir-drops-state. Aliased locally so every call site below is unchanged.
local safe_dir_entries = require("core.fs.engine.dir").entries

local function has_common_hotstring_groups(dir)
	if type(dir) ~= "string" or dir == "" then return false end
	local ok_attr, attr = pcall(hs.fs.attributes, dir)
	if not ok_attr or type(attr) ~= "table" or attr.mode ~= "directory" then
		return false
	end
	for _, fname in ipairs(safe_dir_entries(dir)) do
		if hotstring_category_stem(fname) then return true end
	end
	return false
end

if not has_common_hotstring_groups(configured_hotstrings_dir) and has_common_hotstring_groups(bundled_hotstrings_dir) then
	hotstrings_dir = bundled_hotstrings_dir
	Logger.info(LOG, "No shared hotstring groups in '%s' — using bundled directory '%s'.",
		configured_hotstrings_dir, hotstrings_dir)
end

-- Language packs declared by the shared index ([languages]); each category file
-- lives at <language>/<stem>.toml and loads as the group "<language>_<stem>".
-- Declared here, above the resolver closure below that reads them.
local HotstringLanguages = require("hotstrings.engine.languages")
local language_packs  = {}

--- Absolute path of one language pack's category file. The configured directory
--- wins when it carries the pack, the bundled tree otherwise, so a user who
--- copied the neutral packs into their own folder still gets every language.
--- @param language string
--- @param stem string
--- @return string|nil
local function language_pack_path(language, stem)
	for _, root in ipairs({ hotstrings_dir, bundled_hotstrings_dir }) do
		local candidate = root .. language .. "/" .. stem .. ".toml"
		local ok_attr, attr = pcall(hs.fs.attributes, candidate)
		if ok_attr and type(attr) == "table" and attr.mode == "file" then return candidate end
	end
	return nil
end

--- Whether a category file is the user's own copy: the configured hotstrings
--- folder is in use and holds it. An extension binding replaces the bundled
--- file of a category, never that copy (ExtensionPacks.route).
--- @param path string|nil
--- @return boolean
local function is_user_hotstrings_copy(path)
	return type(path) == "string" and hotstrings_dir ~= bundled_hotstrings_dir
		and path:sub(1, #hotstrings_dir) == hotstrings_dir
end

-- Discover the extension packs once for this boot — the bundled ones, the
-- committed generations of installed layouts, then the user's folder — before
-- the override resolver, the loader and the menu read them, so all three
-- describe the same packs. A pack, root or installed-layouts record that cannot
-- be read is logged and left out: one optional folder never costs the keymap.
local ExtensionPacks = require("hotstrings.engine.catalogue.extension_packs")
ExtensionPacks.discover()

-- Initialise the hotstrings_config module so per-group delays and tooltip
-- colors can be resolved from the TOML metadata + the shared user override
-- file. The resolver routes the personal category through the (possibly
-- relocated) personal_hotstrings.toml; everything else lives in `hotstrings_dir`.
do
	local hotstrings_config = require("hotstrings.engine.catalogue.config")
	local override_path = config_paths.get_config_dir()
	override_path = require("core.fs.engine.native_path").with_trailing_separator(override_path) .. "hotstrings_config.toml"
	local hotstring_config_ready = hotstrings_config.init({
		override_path = override_path,
		current_override_path = function()
			return require("core.fs.engine.native_path").without_trailing_separators(config_paths.get_config_dir()) .. "/hotstrings_config.toml"
		end,
		delay_transaction = keymap.with_hotstring_delays,
		-- The base expansion delay the overrides are offsets of is the keymap's,
		-- which the preferences set from hotstrings.expansion_delay.
		base_delay = keymap.get_base_delay,
		toml_resolver = function(category)
			-- A namespaced extension pack names its own discovered file, and a
			-- category an extension binds whole reads its metadata from it,
			-- unless the user's folder holds their own copy, which is what loads.
			local bound = ExtensionPacks.source(category)
			if bound then
				local own = hotstrings_dir .. category .. ".toml"
				local ok_attr, attr = pcall(hs.fs.attributes, own)
				if is_user_hotstrings_copy(own) and ok_attr and type(attr) == "table" and attr.mode == "file" then
					return own
				end
				return bound
			end
			if category == "personal" then
				return config_paths.get("PersonalTomlPath")
			end
			local personal_components = require("hotstrings.engine.catalogue.personal_files").components(category)
			if personal_components then
				return (config_paths.get("PersonalHotstringsDir"):gsub("/+$", "")
					.. "/" .. table.concat(personal_components, "/"))
			end
			-- Extension personal TOML groups: personal_ext_<stem> → hotstrings/<stem>.toml
			local ext_stem = category:match("^personal_ext_(.+)$")
			if ext_stem then
				return config_paths.get("PersonalHotstringsDir") .. ext_stem:gsub("__", "/") .. ".toml"
			end
			-- Language pack groups: "<language>_<stem>" → <language>/<stem>.toml.
			for _, pack in ipairs(language_packs) do
				for _, stem in ipairs(pack.categories) do
					if category == HotstringLanguages.group_id(pack.id, stem) then
						return language_pack_path(pack.id, stem)
					end
				end
			end
			return hotstrings_dir .. category .. ".toml"
		end,
		-- The sections a layout extension supplies for a category, exactly as the
		-- keymap loads them, so the settings window lists and resets them too.
		section_sources_resolver = function(category, path)
			local _, sources = ExtensionPacks.route(category, path, is_user_hotstrings_copy(path))
			return sources
		end,
	})

	if hotstring_config_ready ~= true then error("hotstring override owner did not initialize") end
	-- The delays it projects onto the registry are offsets of the base: project
	-- them again whenever the base changes, and migrate the old file once it is known.
	keymap.on_base_delay_change(hotstrings_config.refresh_delays)

	-- Wire the config window so it can discover personal + extension files.
	local ok_cw, cw = pcall(require, "hotstrings.ui.hotstrings_config_window")
	if ok_cw and cw and type(cw.setup) == "function" then
		local extensions_dir = base_dir .. "../extensions"
		cw.setup({
			personal_dir   = config_paths.get("PersonalHotstringsDir"),
			extensions_dir = extensions_dir,
			-- A getter: the index is parsed further down, after this setup.
			language_packs = function() return language_packs end,
		})
	end
end





-- =================================
-- =================================
-- ======= 3/ Config Priming =======
-- =================================
-- =================================

-- Magic key (the hotstring trigger character) defaults here; a user's custom
-- value and per-section enabled states are restored from config.toml by
-- menu_state during menu start (the v2 config is TOML, not the legacy config.json).
local magic_key = ManifestReader.default_for(require("settings.engine.keys").KEY.HOTSTRINGS_TRIGGER_CHAR)

-- Pass the trigger char to keymap before loading files so magic-key hotstrings
-- register against the right character.
if keymap.set_trigger_char then
	keymap.set_trigger_char(magic_key)
end





-- ===========================================
-- ===========================================
-- ======= 4/ TOML Discovery & Loading =======
-- ===========================================
-- ===========================================

local ordered_names   = nil
local module_sections = nil

do
	-- Use the shared toml_codec instead of a hand-rolled parser so _index.toml
	-- gains full TOML support (multi-line strings, nested inline tables, etc.)
	-- without maintaining a second parser that can drift from the codec.
	local TomlCodec = require("core.text.engine.toml_codec.codec")

	local fh = io.open(hotstrings_dir .. "_index.toml", "r")
	if fh then
		local raw = fh:read("*a")
		fh:close()
		local ok, data = pcall(TomlCodec.decode, raw)
		if ok and type(data) == "table" then
			local menu = data.menu
			if type(menu) == "table" and type(menu.categories_order) == "table" then
				ordered_names = menu.categories_order
			end
			if type(data.modules) == "table" then
				module_sections = data.modules
			end
			language_packs = HotstringLanguages.packs(data)
		end
	end
end


local toml_set = {}
for _, fname in ipairs(safe_dir_entries(hotstrings_dir)) do
	-- Metadata files (_index.toml, defaults.toml) are not hotstring groups.
	local stem = hotstring_category_stem(fname)
	if stem then toml_set[stem] = fname end
end

local toml_fnames = {}



-- ====================================
-- ===== 4.1) Private Files First =====
-- ====================================

local PRIVATE_STEMS  = { personal = true }
local private_fnames = {}
for stem, fname in pairs(toml_set) do
	if PRIVATE_STEMS[stem] then table.insert(private_fnames, fname) end
end
table.sort(private_fnames)
for _, fname in ipairs(private_fnames) do
	toml_set[fname:match("^(.-)%.toml$")] = nil
	table.insert(toml_fnames, fname)
end



-- ====================================
-- ===== 4.2) Index-Ordered Files =====
-- ====================================

if ordered_names then
	for _, name in ipairs(ordered_names) do
		if toml_set[name] then
			table.insert(toml_fnames, toml_set[name])
			toml_set[name] = nil
		end
	end
end



-- ===============================================
-- ===== 4.3) Remaining Files Alphabetically =====
-- ===============================================

local remaining = {}
for _, fname in pairs(toml_set) do table.insert(remaining, fname) end
table.sort(remaining)
for _, fname in ipairs(remaining) do table.insert(toml_fnames, fname) end

local hotfiles = {}
local hotfile_paths = {}
local personal_files = {}
-- Defer sorting for the entire startup load: personal, dynamic, and TOML files all
-- feed into the same mappings list. A single flush_sort() at the end collapses
-- what used to be 8+ full O(N log N) passes into one.
-- Loading order determines group_order (asc = higher priority), so personal
-- hotstrings must be registered FIRST to beat same-length common hotstrings.
keymap.defer_sort()
-- « Ne plus jamais corriger ce mot »: the loader skips a disabled entry while
-- it reads the files below, so the saved list is published before the first
-- group. The menu state publishes the same settings again once it starts.
if keymap.set_language_settings({
	typed_languages = boot_saved_prefs.typed_languages,
	typed_languages_apps = boot_saved_prefs.typed_languages_apps,
	disabled_entries = boot_saved_prefs.disabled_entries,
	disabled_apps = boot_saved_prefs.hotstrings_disabled_apps,
	personal_only_apps = boot_saved_prefs.hotstrings_personal_only_apps,
}) ~= true then
	error("the typed-language settings did not commit before the hotstring groups load")
end
Boot.mark("TOML discovery + ordering")
Boot.stage("Hotstring groups registered (personal + dynamic + common)")





-- ==================================
-- ==================================
-- ======= 5/ Post-load Hooks =======
-- ==================================
-- ==================================



-- ==================================
-- ===== 5.1) Custom Hotstrings =====
-- ==================================

-- Loaded FIRST so their group_order is lowest (= highest priority).
-- Priority order: personal > personal_ext_* > dynamic > common TOMLs > repeat.
-- personal_hotstrings.toml lives in <config_dir>/hotstrings/ (configurable via
-- the paths editor). Additional *.toml files placed in the same folder are loaded
-- automatically as extra personal extension groups in alphabetical order by stem.
-- The personal group + recursive extension scan live in infra/personal_hotstrings;
-- it registers each group with keymap and returns them in load order so they keep
-- the lowest group_order (= highest priority). Extracted from init.lua Section 5.1.
personal_files = require("hotstrings.engine.catalogue.personal_hotstrings").load({
	bundled_hotstrings_dir = bundled_hotstrings_dir,
	saved_preferences = boot_saved_prefs,
})
for _, g in ipairs(personal_files) do
	table.insert(hotfiles, g.name)
	hotfile_paths[g.name] = g.path
end
Boot.sub("personal hotstrings")

-- Extension packs next: the package tier sits between the personal groups and
-- the bundled ones. Each pack registers under its namespaced ext: key and stays
-- off until the canonical preferences applied before keymap.start say otherwise.
for _, group in ipairs(ExtensionPacks.load(ExtensionPacks.catalogue(), keymap)) do
	table.insert(hotfiles, group.name)
	hotfile_paths[group.name] = group.path
end

Boot.sub("extension packs")

-- Dynamic hotstrings (personal info, date triggers, etc.) — after personal,
-- before common TOMLs, so dynamic rules beat same-length common hotstrings.
Logger.debug(LOG, "Starting dynamic hotstrings module…")
local personal_info_toml_path = config_paths.get("PersonalInfoTomlPath")
local dynamic_hotstrings_started = dynamic_hotstrings.start(base_dir, keymap, personal_info_toml_path)
if dynamic_hotstrings_started ~= true then
	error("dynamic_hotstrings.start did not commit")
end
local boot_user_code_time = boot_saved_prefs.dynamichotstrings_user_code_time_activation_seconds
if boot_user_code_time == nil then boot_user_code_time = dynamic_hotstrings.DEFAULT_STATE.dynamichotstrings_user_code_time_activation_seconds end
local boot_user_code_enabled = boot_saved_prefs.dynamichotstrings_user_code_enabled
if boot_user_code_enabled == nil then boot_user_code_enabled = dynamic_hotstrings.DEFAULT_STATE.dynamichotstrings_user_code_enabled end
if dynamic_hotstrings.set_user_code_time_activation(boot_user_code_time) ~= true then
	error("canonical programmable-hotstring interval did not commit before eventtap startup")
end
-- A malformed executable source disables only this optional user feature.
if dynamic_hotstrings.set_user_code_enabled(boot_user_code_enabled) ~= true then
	Logger.error(LOG, "Programmable hotstrings remain closed after source admission refusal.")
end
local boot_personal_info = boot_saved_prefs.personal_info
if boot_personal_info == nil then boot_personal_info = dynamic_hotstrings.DEFAULT_STATE.personal_info end
if dynamic_hotstrings.set_enabled(boot_personal_info) ~= true
	or dynamic_hotstrings.is_enabled() ~= boot_personal_info then
	error("canonical personal-info preference did not commit before eventtap startup")
end
table.insert(hotfiles, "dynamichotstrings")
Boot.sub("dynamic hotstrings")

-- Common TOML hotstring files — lowest priority among user-visible groups.
-- A layout extension may bind a category, or some of its sections, to its own
-- file: the bound rules keep the category and its common tier.
Logger.debug(LOG, "Loading common TOML hotstring files…")
local _toml_load_t0 = hs.timer.secondsSinceEpoch()
local CommonHotstringsBoot = require("hotstrings.engine.common_hotstrings_boot")
local common_file_count = 0
local carried_categories = {}
-- Whether every bundled source loaded, and which categories list the build's own
-- sections (a user copy or an extension route lists another file's): the
-- choice catalogue is published only from a complete load.
local bundled_complete = true
local build_sections = {}
-- Each category's own file (the driver's or the user's copy), before any
-- extension route: a live extension change routes it again (extension_live).
local bundled_sources = {}
local slowest_common_ms, slowest_common_name = 0, "none"
for _, fname in ipairs(toml_fnames) do
	local name = fname:match("^(.-)%.toml$")
	local own = hotstrings_dir .. fname
	bundled_sources[name] = own
	local path, section_sources = ExtensionPacks.route(name, own, is_user_hotstrings_copy(own))
	Logger.debug(LOG, string.format("Loading TOML file: %s…", name))
	local PhaseStats = require("metrics.engine.perf.phase_stats")
	local load_started = PhaseStats.now()
	local receipt = CommonHotstringsBoot.load(keymap, name, path, section_sources, hotfiles, hotfile_paths)
	local load_ms = PhaseStats.stop("hotstring_load.common_file", load_started)
	if load_ms > slowest_common_ms then slowest_common_ms, slowest_common_name = load_ms, name end
	if receipt.committed then common_file_count = common_file_count + 1 else bundled_complete = false end
	build_sections[name] = receipt.committed and path == own and section_sources == nil
		and not is_user_hotstrings_copy(own)
	carried_categories[name] = true
end
Boot.sub("common hotstring files")
Logger.evidence(LOG, "Common hotstring load: %d file(s), slowest '%s' %.1f ms.",
	common_file_count, slowest_common_name, slowest_common_ms)
-- Language packs after the neutral files. A declared pack whose file is missing
-- is a broken install: it is logged as an error rather than silently absent from
-- the menu.
local language_file_count = 0
for _, pack in ipairs(language_packs) do
	for _, stem in ipairs(pack.categories) do
		local name = HotstringLanguages.group_id(pack.id, stem)
		local own = language_pack_path(pack.id, stem)
		bundled_sources[name] = own
		local path, section_sources = ExtensionPacks.route(name, own, is_user_hotstrings_copy(own))
		if path then
			Logger.debug(LOG, string.format("Loading language TOML file: %s…", name))
			local receipt = CommonHotstringsBoot.load(keymap, name, path, section_sources, hotfiles, hotfile_paths)
			carried_categories[name] = true
			if receipt.committed then language_file_count = language_file_count + 1 else bundled_complete = false end
			build_sections[name] = receipt.committed and path == own and section_sources == nil
				and not is_user_hotstrings_copy(own)
		else
			bundled_complete = false
			Logger.error(LOG, string.format("Language pack file %s/%s.toml is missing.", pack.id, stem))
		end
	end
end
Boot.sub("language hotstring files")
-- A category an extension binds whole is its file even when no bundled file
-- carries it. Sections bound into a category this driver does not carry have
-- no metadata to join, so they are reported instead of guessed.
for _, route in ipairs(ExtensionPacks.unbundled_routes(carried_categories)) do
	if route.path then
		CommonHotstringsBoot.load(keymap, route.category, route.path, route.section_sources, hotfiles, hotfile_paths)
	else
		Logger.error(LOG, "An extension binds sections of '%s', a category this driver does not carry.",
			route.category)
	end
end
-- A layout extension installed or removed later is applied in place: the live
-- applier replays these routes for the new generation against the same lists.
require("hotstrings.engine.catalogue.extension_live").init({
	keymap = keymap,
	hotfiles = hotfiles,
	hotfile_paths = hotfile_paths,
	bundled_source = function(category)
		local own = bundled_sources[category]
		return own, is_user_hotstrings_copy(own)
	end,
	is_personal_group = require("hotstrings.engine.catalogue.personal_hotstrings").is_personal_group,
	config = require("hotstrings.engine.catalogue.config"),
	packs = ExtensionPacks,
})
-- The cleanup judges an explicit category or section choice against what this
-- build shipped, once every bundled source loaded. A personal file, an extension
-- pack or a dynamic group is never judged: its absence may be temporary.
if bundled_complete then
	local PersonalHotstrings = require("hotstrings.engine.catalogue.personal_hotstrings")
	local Extensions = require("hotstrings.engine.extensions")
	local ChoiceCatalogue = require("hotstrings.engine.matcher.choice_catalogue")
	local published = ChoiceCatalogue.publish(ChoiceCatalogue.loaded(keymap.get_sections, build_sections, function(id)
		return PersonalHotstrings.is_personal_group(id) or Extensions.parse_category_key(id) ~= nil
			or id == "dynamichotstrings"
	end))
	if published ~= true then error("the hotstring choice catalogue did not publish at boot") end
else
	Logger.warn(LOG, "A bundled hotstring source did not load; explicit category choices stay unjudged this session.")
end
Logger.info(LOG, string.format("Loaded %d TOML hotstring file(s) and %d language file(s) in %.1fms.",
	common_file_count, language_file_count, (hs.timer.secondsSinceEpoch() - _toml_load_t0) * 1000))
-- Surface the snapshot-cache hit rate at INFO so the boot log shows whether the
-- hotstring load took the fast (cached) path. A miss-heavy boot (e.g. right after
-- an edit, or a stale cache dir) explains a slower "Hotstring groups registered".
do
	local ok_cache, toml_cache = pcall(require, "core.fs.adapters.toml_cache")
	if ok_cache and type(toml_cache) == "table" and type(toml_cache.stats) == "function" then
		local s = toml_cache.stats()
		Logger.info(LOG, string.format("TOML snapshot cache: %d hit(s), %d miss(es), %d write(s) (enabled=%s).",
			s.hits or 0, s.misses or 0, s.writes or 0, tostring(s.enabled)))
	end
end
Boot.sub("choice catalogue and cache stats")
Boot.mark("Hotstring groups registered (personal + dynamic + common)")
-- Read each category's TOML metadata on run-loop turns from now on, so the
-- first preview of a category reads memory instead of its file on the keystroke
if require("hotstrings.engine.catalogue.config").prewarm_meta(keymap.list_toml_groups()) ~= true then
	Logger.error(LOG, "The hotstring category metadata is read on each category's first preview this session.")
end
Boot.stage("Final mapping sort + tail-index rebuild")

-- Single final sort covering personal + dynamic + common TOML groups.
local _sort_t0 = hs.timer.secondsSinceEpoch()
keymap.flush_sort()
Logger.info(LOG, string.format("Final mapping sort completed in %.1fms.",
	(hs.timer.secondsSinceEpoch() - _sort_t0) * 1000))
Boot.mark("Final mapping sort + tail-index rebuild")
Boot.stage("Keymap engine started")

-- Start the keymap eventtap engine after all TOML groups are loaded and sorted.
-- This call was previously auto-invoked at the end of hotstrings/engine/expander/init.lua
-- (M-13 fix), which started the taps before Karabiner and hotstrings were ready.
if keymap.migrate_legacy_section_settings() ~= true then
	error("legacy hotstring section settings could not be migrated before eventtap startup")
end
if keymap.apply_hotstring_preferences(boot_saved_prefs) ~= true then
	error("canonical hotstring preferences did not commit before eventtap startup")
end
-- The layout emulation the keymap tap types through. A layout it cannot read
-- is an ERROR of its owner and the system layout keeps typing; only a broken
-- owner (a raise) stops the boot.
keymap.start_layout_emulation()
local keymap_started = keymap.start()
if keymap_started ~= true then
	error("keymap.start did not commit")
end
-- The dictionary layer's ports; its dictionaries load only once the boot is
-- complete (mark_ready below), on a timer turn of their own.
local DictionaryLayer = require("dictionary.engine.dictionary_layer")
DictionaryLayer.init(require("dictionary.engine.layer_ports").production())
if keymap.set_dictionary_settings(DictionaryLayer.of_state(boot_saved_prefs)) ~= true then
	error("the dictionary settings did not commit before the keymap ran")
end
-- Typography reads its rules now only when its switch is on; a refusal leaves it off.
keymap.set_typography_settings(require("hotstrings.engine.dynamic.typography.typography_settings").of_state(boot_saved_prefs))
Boot.mark("Keymap engine started")
Boot.stage("UI: karabiner.init")





-- =============================
-- =============================
-- ======= 6/ UI Startup =======
-- =============================
-- =============================

-- Initialize the Karabiner bridge (starts trackpad watcher + loads feature flags)
-- The FileSystem adapter is injected so KE config path resolution goes through
-- the port boundary (hs.fs.pathToAbsolute) instead of raw os.getenv("HOME").
boot_note("Remap guardian status reported by the launcher: %s.",
	tostring(os.getenv("ERGOPTI_REMAP_GUARDIAN_STATUS") or "absent"))
-- An engine that could not load costs the remapping, never the app: nothing of
-- it is wired, so no rule, source or listener is left waiting for it, and the
-- user is told. An engine that loaded and then refuses still ends the boot.
if ok_karabiner then
	-- Only a script chord that runs an action gets its Karabiner sentinel rule:
	-- every regeneration reads the plan of the script-control owner, which asks
	-- for a new one whenever a slot or the chords' switch changes.
	if type(karabiner) ~= "table" or karabiner.set_script_chords_source(shortcuts.karabiner_script_chords) ~= true then
		error("karabiner.set_script_chords_source did not commit")
	end
	-- The games of layout.game_keys_apps keep their keys native: every regeneration
	-- reads them from config.toml through game chat mode, started with the keymap.
	if karabiner.set_game_apps_source(require("hotstrings.engine.expander.game_chat_mode").listed_games) ~= true then
		error("karabiner.set_game_apps_source did not commit")
	end
	-- An emulated layout's custom modifier on Caps Lock (Neo 2's Mod3) is held
	-- only through Karabiner, which relays Caps Lock to the emulation: every
	-- regeneration reads the emulation's state, and a reload that changes it asks
	-- for a new one while the integration is on.
	do
		local LayoutEmulation = require("layouts.engine.registry.emulation")
		if karabiner.set_caps_lock_level_source(LayoutEmulation.caps_lock_level) ~= true then
			error("karabiner.set_caps_lock_level_source did not commit")
		end
		LayoutEmulation.set_caps_lock_relay({
			relayed = karabiner.get_enabled,
			changed = function()
				if karabiner.get_enabled() then karabiner.regenerate() end
			end,
		})
	end
	-- The virtual keyboard type the deployed karabiner.json carries is the user's
	-- choice (config.toml [layout] virtual_keyboard, Automatic by default). It is
	-- read from the file on every regeneration, so a choice persisted by the menu is
	-- the one the next deploy writes. An unreadable file refuses the deploy instead
	-- of guessing a product.
	do
		local virtual_keyboard_default = require("menu.engine.manifest_reader").default_for(require("settings.engine.keys").KEY.LAYOUT_VIRTUAL_KEYBOARD)
		local registered = type(karabiner) == "table" and karabiner.set_virtual_keyboard_source(function()
			-- Read-only: a retired key an older release left is warned and ignored, never a refusal.
			local flat, _, reason, key_path = Preferences.current_view(config_paths.get("ConfigTomlPath"), true)
			if flat == nil then
				error("config.toml cannot be read (" .. tostring(reason) .. (key_path and (" at " .. key_path) or "")
					.. "), so the virtual keyboard choice is unknown")
			end
			if flat.layout_virtual_keyboard == nil then return virtual_keyboard_default end
			return flat.layout_virtual_keyboard
		end)
		if registered ~= true then error("karabiner.set_virtual_keyboard_source did not commit") end
	end
	if type(karabiner) ~= "table" or karabiner.init(file_system) ~= true then
		error("karabiner.init did not commit")
	end
	-- Tap-holds stay off until the remap guardian is allowed in the background,
	-- which nothing told the user: its first requires_approval answer now opens
	-- the numbered Login Items steps. A failure here only costs those steps (the
	-- approval notice keeps its banner), never the boot.
	do
		local presenter_ok, registered = xpcall(function()
			return karabiner.set_approval_presenter(function()
				return require("onboarding.ui.permission_dialog.login_items_guide").offer(karabiner)
			end)
		end, debug.traceback)
		if presenter_ok ~= true or registered ~= true then
			Logger.error(LOG, "Login Items steps unavailable; the approval banner remains: %s.", tostring(registered))
		end
	end
	-- Rules an older ErgoptiPlus left in karabiner.json can refuse every deploy:
	-- the first refusal offers their removal in a dialog. A failure here only
	-- costs that dialog (the Tap-Holds menu row keeps the removal), never the boot.
	do
		local presenter_ok, registered = xpcall(function()
			return karabiner.set_legacy_cleanup_presenter(function()
				return require("keyboard.ui.legacy_rules_cleanup").offer(karabiner)
			end)
		end, debug.traceback)
		if presenter_ok ~= true or registered ~= true then
			Logger.error(LOG, "Legacy-rule cleanup dialog unavailable; the Tap-Holds menu keeps it: %s.",
				tostring(registered))
		end
	end
	-- The rules signal the event taps only while these can hear them; the boot's own
	-- deploy, below, already reads the gate.
	EventTapGate.on_change("remap_rules", function()
		if Boot.is_complete() and karabiner.get_enabled() then karabiner.regenerate() end
	end)
else
	local sent, notice_error = require("core.ui.engine.notifications").notify(i18n.get("startup.remap_unavailable_title"), i18n.get("startup.remap_unavailable"), "error")
	if not sent then Logger.error(LOG, "The missing-remapping notice was not shown: %s.", tostring(notice_error)) end
end
Boot.mark("UI: karabiner.init")
Boot.stage("UI: menu.start (menubar + state sync + engines + LLM handler)")

-- Once per boot, over the final remap facade: every feature the manifest marks
-- `requires = ["remap_runtime"]` greys while this probe answers false
-- (common/menu/engine/capabilities.lua). A facade that failed to load is nil,
-- which the probe answers as a missing engine.
require("tap_hold.ui.tap_holds_status").register_capability(karabiner)

-- The text selected at the press starts a new hotstring. Registered here: the
-- reader reaches the actions, which reach the menu session.
require("core.ui.ui.window_toggle").set_shortcut("hotstring_editor",
	require("hotstrings.ui.hotstring_editor.opening").open_from_shortcut)

Logger.debug(LOG, "Starting user interface components…")
-- From here on a session without the engine uses its stand-in, which is off.
local karabiner = karabiner or require("keyboard.engine.absent")
local menubar = menu.start(
	base_dir, hotfiles, gestures,
	keymap, dynamic_hotstrings, module_sections,
	karabiner, hotfile_paths, ExtensionPacks.catalogue(), personal_files,
	(config_paths.get("PersonalHotstringsDir") or ""):gsub("/+$", "")
)
-- nil means no tray: the menubar, its native menu or the preference rollback
-- could not settle. Ignoring it still logged "boot SUCCESSFUL" with no menu.
if menubar == nil then
	Logger.error(LOG, "Menubar startup did not commit; no tray menu is available.")
	error("menu.start did not commit")
end
Boot.mark("UI: menu.start (menubar + state sync + engines + LLM handler)")
Boot.stage("UI: menu ready")

-- The retired VS Code bridge is not a boot prerequisite. The standard caret
-- locator remains in the tooltip renderer; loaded legacy owners still retire.

-- Script control (the AltGr+Enter/Backspace/Escape panic-button tap) was moved
-- to Section 1 (Module Pre-start) so the panic button exists for the entire
-- boot, not only after the LLM/TOML/keymap steps have completed (F-MED-19).
Logger.info(LOG, "User interface initialized successfully.")
Boot.mark("UI: menu ready")
Boot.stage("File watchers armed")



-- =======================================
-- ===== 6.1) Post-reload UI Restore =====
-- =======================================

-- Cmd+Shift+R in the application's own windows opens the bug report.
require("diagnostics.ui.report_shortcut").start(function()
	return require("diagnostics.ui.healthcheck.report").report_bug({})
end)

-- The history of what the user copies, once the menu has applied its settings.
-- Without it, everything else still works: a refusal is logged, not fatal.
Logger.pcall(LOG, function()
	return require("clipboard.engine.history_owner").start({ paused = require("shortcuts.engine.script_control").is_paused })
end)

-- Reopen any UIs that were open before the last file-watcher-triggered reload
ui_restore.restore()





-- ================================
-- ================================
-- ======= 7/ File Watchers =======
-- ================================
-- ================================

-- Auto-reload file watchers (hotstrings dir + personal tree + project .lua) live
-- in infra/file_watchers; _G.script_watchers (the GC root the shutdown callback
-- stops) is populated there. Extracted from init.lua Section 7 — same behaviour.
local file_watchers_committed = require("core.fs.engine.file_watchers").start({
	hotstrings_dir          = hotstrings_dir,
	base_dir                = base_dir,
	personal_hotstrings_dir = require("core.fs.engine.native_path").without_trailing_separators(config_paths.get("PersonalHotstringsDir") or ""),
	personal_info_path       = personal_info_toml_path,
	-- Files this session writes itself. hotstrings_dir resolves to the config
	-- ROOT whenever that root holds an ordinary .toml (it does — wrap_symbols),
	-- and the pathwatcher is recursive, so these two would otherwise register as
	-- external edits: every save_prefs — every menu toggle — reloaded the whole
	-- driver, and every layout change regenerated tap_hold.toml and did
	-- it again. Resolved from menu_paths so the watcher and the writers cannot
	-- disagree about where these files are.
	self_written_files      = {
		config_paths.get("ConfigTomlPath"),
		config_paths.get("TapHoldConfigPath"),
	},
	-- config.toml change events revise the preferences owner's disk proof, which
	-- the physical-shortcut admission reads instead of the file on every key.
	config_source           = {
		path      = config_paths.get("ConfigTomlPath"),
		on_change = function()
			require("settings.engine.preferences.preferences").note_source_event(config_paths.get("ConfigTomlPath"))
		end,
	},
	-- Runtime store, not source: the TOML snapshot cache writes .lua files, so
	-- wherever a watched tree contains it every cache refresh would trigger a
	-- full reload — and the reload re-warms the cache.
	ignored_dirs            = { TOML_CACHE_DIR },
	-- The personal hotstrings tree is usually a SEPARATE git repository from the
	-- driver, so a pull there must be gated by its own .git, not the driver's.
	-- A developer app also reloads on shared Lua edits; a packaged tree never changes.
	shared_source_dir       = require("core.lifecycle.engine.dev_source").is_active() and (logger_shared_root .. "") or nil,
	git_roots               = {
		base_dir,
		require("core.fs.engine.native_path").without_trailing_separators(config_paths.get("HotstringsDirPath") or ""),
	},
})
if file_watchers_committed ~= true then
	Logger.error(LOG, "Auto-reload file-watcher startup did not commit.")
	error("file-watcher startup did not commit")
end





-- ===================================
-- ===================================
-- ======= 8/ Post-boot Warmup =======
-- ===================================
-- ===================================

Boot.mark("File watchers armed")

-- A configuration folder on a network share slows typing: warn once per start,
-- on a later turn so the volume read never delays the boot that arms input.
do
	local _, armed = TimerScheduler.after(0, function()
		require("settings.engine.folder_locality").check(config_paths.get_config_dir())
	end)
	if armed ~= true then
		Logger.error(LOG, "The configuration folder volume check could not be scheduled.")
	end
end
Boot.stage("Boot complete (post-init deferrals scheduled)")


--- Schedules one post-boot deferral through the owning scheduler. A raw
--- hs.timer.doAfter whose handle nobody keeps is finalized by Hammerspoon's
--- garbage collector before it fires: the callback silently never runs (field
--- report 2026-12-20: the probe cleanup never logged a line in three builds).
--- @param label string What the deferral does, for the refusal log.
--- @param delay_sec number Delay in seconds, read from the timings.
--- @param callback function Zero-arity work.
local function schedule_boot_deferral(label, delay_sec, callback)
	local _, armed = TimerScheduler.after(delay_sec, callback)
	if armed ~= true then
		Logger.error(LOG, "The post-boot %s could not be scheduled.", label)
	end
end

-- Warm up macOS WebKit in the background so the first dashboard open is
-- not penalised by the framework load (~1-2 s).  Deferred so it never
-- blocks the boot critical path.
schedule_boot_deferral("WebKit warm-up", require("core.timing.engine.timings").sec("ui", "webkit_warmup_delay_ms"), function()
	pcall(function() require("core.ui.ui.builder").warmup_webkit() end)
end)

-- A reload closed every window but kept the process and its Dock icon.
require("core.ui.engine.dock_icon").start()

-- The setup wizard's last answer: the import dialog it asked for before the
-- reload that applied its answers, once the menu and its editor are up.
schedule_boot_deferral("setup wizard import", 0, function()
	require("onboarding.engine.import_request").open_pending(Storage,
		function() return require("hotstrings.ui.hotstring_editor").open("import") == true end,
		function()
			require("core.ui.engine.notifications").notify(i18n.get("common.error_title"),
				i18n.get("import.onboarding.open_failed"), "error")
		end)
end)

-- Name once each config.toml entry no reader of this build uses, as the
-- Windows loader does at startup: the warning behind what « Nettoyer
-- config.toml » offers. Off the boot critical path; a failure is logged with
-- its traceback, never lost in the timer's dispatch.
schedule_boot_deferral("unused configuration check", require("core.timing.engine.timings").sec("ui", "unused_keys_warning_delay_ms"), function()
	local listed, list_err = xpcall(function()
		require("settings.ui.menu.unused_keys_cleanup").warn_unused(config_paths.get("ConfigTomlPath"))
	end, debug.traceback)
	if not listed then
		Logger.error(LOG, "Unused configuration entries could not be listed: %s", tostring(list_err))
	end
end)

-- One line names the triggers the loaded sources resolve against each other. It
-- compares the whole catalogue and only the log reads it: no key waits for it.
schedule_boot_deferral("hotstring collision report", require("core.timing.engine.timings").sec("ui", "collision_report_delay_ms"), function()
	local reported, line = xpcall(keymap.collision_report, debug.traceback)
	if not reported then
		Logger.error(LOG, "The hotstring collisions could not be listed: %s", tostring(line))
	elseif line then
		Logger.info(LOG, "%s", line)
	end
end)

-- A layout installed while the session ran is turned on by macOS only at the
-- next login (macOS 26): its record is owned from here, and once the boot
-- settles each recorded layout is confirmed on (and selected when the user
-- asked to use it) or logged as still off.
local PendingLayoutActivation = require("layouts.engine.pending_layout_activation")
PendingLayoutActivation.init(PendingLayoutActivation.production_deps())
-- The input-source field probe's leftover EPProbe* layouts are removed first:
-- the enabled-list edit takes one change at a time, so the resume follows it.
local ProbeLeftovers = require("layouts.engine.probe_leftovers")
ProbeLeftovers.init(ProbeLeftovers.production_deps())
schedule_boot_deferral("keyboard layout checks", require("core.timing.engine.timings").sec("ui", "pending_layout_activation_delay_ms"), function()
	local reported, report_err = xpcall(require("layouts.engine.registry.install").report_duplicate_bundles, debug.traceback)
	if not reported then
		Logger.error(LOG, "The duplicate keyboard-layout bundles could not be listed: %s", tostring(report_err))
	end
	local function resume_pending()
		local resumed, resume_err = xpcall(PendingLayoutActivation.resume, debug.traceback)
		if not resumed then
			Logger.error(LOG, "The pending keyboard layouts could not be checked: %s", tostring(resume_err))
		end
	end
	local cleaned, clean_err = xpcall(ProbeLeftovers.run, debug.traceback, resume_pending)
	if not cleaned then
		Logger.error(LOG, "The input-source probe leftovers could not be removed: %s", tostring(clean_err))
		resume_pending()
	end
end)

Boot.mark("Boot complete (post-init deferrals scheduled)")
Boot.complete()
require("dictionary.engine.layer_ports").mark_ready()
-- A release swap that opened this build keeps it only once it reports ready.
require("updater.engine.boot_ready").report("boot complete")
-- The reload this boot follows, from its reload call to this boot's end.
if _reload_started_epoch_ms then
	local reload_ms = TimerScheduler.now() * 1000 - _reload_started_epoch_ms
	Logger.info(LOG, "Reload completed in %.0f ms (reload call to boot complete).", reload_ms)
	require("core.logger.engine.perf_budget").judge(Logger, LOG, "reload", math.max(0, reload_ms),
		function() return require("core.timing.engine.timings").ms("budgets", "driver_reload_ms") end)
end
-- Permanent phase counters (hot path, menu, boot sub-stages, config parses,
-- child processes): one summary line per family every interval, never at boot.
require("metrics.engine.perf.phase_stats").start()
Logger.info(LOG, "════════════════════════════════════════════════════════════")
Logger.info(LOG, "✅ Hammerspoon boot SUCCESSFUL.")
Logger.info(LOG, "════════════════════════════════════════════════════════════")
Storage.set(HS_BOOT_READY_SETTING_KEY, true)
-- The local reload command, once boot is complete: a reload it requested is
-- completed here by this reloaded state. Optional, so a control that cannot
-- start is logged and the driver runs on.
require("core.lifecycle.engine.driver_control").start({
	pid = assert(tonumber(hs.processInfo.processID), "hs.processInfo.processID is unavailable"),
	request_reload = function(reason, on_aborted)
		return TerminationCoordinator.request_reload_owned(reason, on_aborted)
	end,
})
-- The field run (tools/dev/field-report/collect-macos-field-report.sh): a developer app
-- runs it for its clone, and an installed signed app only when the collector
-- opened it with that clone (the launcher admits ERGOPTI_FIELD_RUN_ROOT only
-- for a folder of this user holding the declaration); otherwise a packaged
-- runtime never even loads the module.
local field_run_root = require("core.lifecycle.engine.dev_source").is_active() and require("core.lifecycle.engine.dev_source").root()
	or os.getenv(require("core.text.engine.identifiers").field_report.environment)
if type(field_run_root) == "string" and field_run_root ~= "" then
	require("diagnostics.engine.field_run.field_run").start({
		root = field_run_root,
		pid = assert(tonumber(hs.processInfo.processID), "hs.processInfo.processID is unavailable"),
	})
end
-- An in-app field report its driver died under (a reload, a quit, a crash)
-- is told now, with the step it stopped at and its partial report's folder:
-- its window died with the previous state.
do
	local told, told_error = pcall(function() return require("diagnostics.ui.field_check").show_interrupted_run() end)
	if not told then Logger.error(LOG, "The interrupted field report notice failed: %s.", tostring(told_error)) end
end
-- Trigger the first Karabiner deploy HERE, after init.lua fully completes: hs.timer callbacks
-- scheduled during module init do not fire reliably, while from this top-level context the
-- event loop is active and the later async timers of prime_ke_for_session fire.
pcall(function()
	if type(karabiner) == "table"
		and type(karabiner.get_enabled) == "function"
		and karabiner.get_enabled()
		and type(karabiner.regenerate) == "function" then
		Logger.info(LOG, "Boot complete — triggering Karabiner async deploy…")
		karabiner.regenerate()
	end
end)
-- A reload while paused starts paused. After the deploy: script control and the lease
-- settle a pause that arrives during one, and a refused one leaves the remaps deployed.
do
	local restored, restore_err = xpcall(pause_handoff.restore, debug.traceback, shortcuts)
	if not restored then Logger.error(LOG, "The pause before the reload could not be restored: %s", tostring(restore_err)) end
end
pcall(function()
	local ok_l, kl = pcall(require, "keyboard.adapters.karabiner.ke_lifecycle")
	if ok_l and kl and type(kl.flush_pending_ready_notification) == "function" then
		kl.flush_pending_ready_notification()
	end
end)
end -- finish_boot_after_onboarding

local post_onboarding_boot_ok, post_onboarding_boot_error = xpcall(
	finish_boot_after_onboarding,
	debug.traceback
)
if post_onboarding_boot_ok ~= true then
	emergency_exit_after_runtime_failure("boot", post_onboarding_boot_error)
	return
end
