--- apps/ergoptia/src/linux/ergopti_hotstrings.lua

--- ==============================================================================
--- MODULE: Ergopti Hotstrings Daemon (Linux)
--- DESCRIPTION:
--- Entry point for the Linux hotstring daemon. Reads keyboard events straight
--- from an evdev device through the keyboard_hook adapter, which holds
--- EVIOCGRAB and re-emits every event through its own uinput device; matches the
--- rolling typing buffer against loaded hotstring definitions; and types
--- expansions as keystrokes resolved against the session's real XKB layout. Runs
--- a pump-based event loop that also services the tray_menu callbacks.
---
--- USAGE:
---   luajit ergopti_hotstrings.lua [OPTIONS]
---
---   --config  <path>   Path to a TOML config file or directory containing
---                       TOML hotstring files. Defaults to
---                       ~/.config/<app folder>/hotstrings/ if that directory exists.
---   --device  <path>   Evdev device to listen on (e.g. /dev/input/event3).
---                       When omitted, device_finder auto-selects the keyboard.
---   --pointer <path>   Evdev pointer to watch even when it is virtual (a
---                       remapper's uinput mouse), beside the detected ones.
---   --layout  <name>   INPUT layout for keycode-to-character mapping: "qwerty"
---                       or "azerty". Default: auto-detect from $XKBLAYOUT.
---   --keymap  <path>   OUTPUT layout override: a keymap dump to type against,
---                       for a session whose keymap cannot be probed. Normally
---                       unnecessary — the layout is read from the server.
---   --tray             Enable the tray icon (needs libayatana-appindicator).
---   --dry-run          Log matches without injecting any keystrokes.
---   --verbose          Raise the log level to debug for this run.
---   --help             Print usage and exit.
---
--- FEATURES & RATIONALE:
--- 1. Pump-based event loop: keyboard_hook.pump() drains whatever the grabbed
---    device has ready, without blocking; tray_menu.pump() services menu
---    callbacks. Both run on each iteration, so the tray and every timer advance
---    whether or not anyone is typing — which was not true while capture went
---    through a blocking pipe read.
--- 2. Modular architecture: each concern (loading, matching, injection, input,
---    metrics, tray) lives in its own adapter/module so individual pieces can
---    be unit-tested or swapped without touching this file.
--- 3. Control routing: Backspace and navigation reset stale buffer state, while
---    bare Enter and Tab reach the matcher as catalogue terminators.
--- 4. Metrics collection: every keypress is forwarded to the metrics collector
---    so WPM and n-gram statistics accumulate for the full daemon session.
--- ==============================================================================


-- =========================================
-- =========================================
-- ======= 1/ Module Search Path ===========
-- =========================================
-- =========================================

-- Resolve the directory that contains this script so relative requires work
-- when the daemon is launched from any working directory.
local SCRIPT_DIR = (function()
	local src = debug.getinfo(1, "S").source
	local path = src:match("^@(.+)$") or "."
	-- Runs before the shared path owner is on package.path, on Linux only,
	-- where a backslash is a filename byte: split at slashes alone.
	return path:match("^(.*)/[^/]+$") or "."
end)()

-- Boot guard. main() runs under the crash reporter, but the code above it does
-- not: a module that will not load from a half-updated tree, or any other error
-- at the top of this file, reached LuaJIT's own handler, which writes to stderr
-- only. A relayed restart sends stderr to /dev/null, so the successor died with
-- nothing in the log and no notice. This file therefore runs itself once more
-- under xpcall; a failure is logged through the sink when it is installed (and
-- reported like a crash), else as a closed bootstrap record, and the process
-- exits non-zero for the supervisor. The guarded re-run and its marker are the
-- macOS driver's too (common/core/lifecycle/engine/entry_guard.lua), loaded by
-- path: the shared tree is not on package.path yet.
local boot_guard = ...

-- The shared tree beside a driver directory (a checkout, a release tarball) or
-- inside it (the .deb, .rpm, Arch and Nix packages stage the driver flat and
-- nest common in it), in core/fs/engine/paths.lua shared_root_from's order.
-- Only the sibling was read once, and every system package died before main.
-- @param dir string A driver directory.
-- @return string
local function shared_tree_of(dir)
	local candidates = assert(loadfile(dir .. "/core/fs/engine/common_folder.lua"))().candidates(dir)
	for _, candidate in ipairs(candidates) do
		local probe = io.open(candidate .. "/core/lifecycle/engine/entry_guard.lua", "rb")
		if probe then probe:close(); return candidate end
	end
	return candidates[#candidates]
end

do
	local entry = assert(debug.getinfo(1, "S").source:match("^@(.+)$"), "the entry point has no file")
	local EntryGuard = assert(loadfile(shared_tree_of(SCRIPT_DIR) .. "/core/lifecycle/engine/entry_guard.lua"))()
	if not EntryGuard.is_guarded(boot_guard) then
		-- LuaJIT drops all compiled code once 1,000 traces or 512 KB of it exist.
		-- The daemon holds about 4,500: a menu rebuild overflowed the cache twice,
		-- and each time the next keys ran interpreted while it compiled again.
		if jit then jit.opt.start("maxtrace=8000", "maxmcode=16384") end
		-- Loading the modules makes about 24 MB, most of it kept: collecting eight
		-- times on the way found little to free. main() turns the collector on
		-- again; the boot after it leaves garbage that would stay as memory.
		collectgarbage("stop")
		-- getfenv: the guarded run keeps the globals this run was given.
		local booted, failure, traceback = EntryGuard.run(entry, nil, getfenv and getfenv(1) or _ENV)
		collectgarbage("restart")
		if booted then return end
		local Sink = package.loaded["core.logger.engine.sink"]
		local BootLogger = package.loaded["core.logger.engine.shim"]
		if type(Sink) == "table" and type(Sink.is_installed) == "function" and Sink.is_installed()
			and type(BootLogger) == "table" then
			pcall(BootLogger.flush_repeats, true)
			pcall(BootLogger.error, "ergopti_hotstrings", "Daemon boot failed before its main loop: %s",
				tostring(traceback or failure))
			local CrashReporter = package.loaded["diagnostics.engine.reports.crash_reporter"]
			if type(CrashReporter) == "table" then
				pcall(CrashReporter.dump, "ergopti_hotstrings", tostring(failure), { stack_trace = traceback })
			end
		else
			-- Before the sink no redaction exists: stderr keeps the text, the file a code.
			pcall(io.stderr.write, io.stderr, "[ergopti_hotstrings] Daemon boot failed: "
				.. tostring(traceback or failure) .. "\n")
			local loaded, BootstrapLog = pcall(require, "core.logger.engine.bootstrap_log")
			if loaded then pcall(BootstrapLog.append, "boot_failed") end
		end
		os.exit(1)
	end
end

-- Prepend the script directory and the shared Lua library to the search path.
local SHARED_LUA_DIR = shared_tree_of(SCRIPT_DIR)
local literal_driver = os.getenv("ERGOPTI_LITERAL_DRIVER_ROOT")
local literal_direct = false
--- The working folder, which a relative script path starts from. A NULL answer is
--- a true value in LuaJIT, so it is compared, never tested.
local function working_folder()
	local ffi = require("ffi")
	ffi.cdef[[char *getcwd(char *, size_t); void free(void *);]]
	local cwd = ffi.gc(ffi.C.getcwd(nil, 0), ffi.C.free)
	if cwd == nil then error("cannot resolve the working folder; was it deleted?", 0) end
	return ffi.string(cwd)
end
if literal_driver and literal_driver ~= "" then
	-- A host program may start a different checkout with our environment.
	-- Accept the roots only when they name this entry point's own directory.
	local ffi = require("ffi")
	ffi.cdef[[char *realpath(const char *, char *); void free(void *); int unsetenv(const char *);]]
	local actual, claimed = ffi.C.realpath(SCRIPT_DIR, nil), ffi.C.realpath(literal_driver, nil)
	local same = actual ~= nil and claimed ~= nil and ffi.string(actual) == ffi.string(claimed)
	if actual ~= nil then ffi.C.free(actual) end
	if claimed ~= nil then ffi.C.free(claimed) end
	if not same then
		for _, name in ipairs({ "ERGOPTI_LITERAL_DRIVER_ROOT", "ERGOPTI_LITERAL_SHARED_ROOT",
			"ERGOPTI_LITERAL_DIRECT", "ERGOPTI_LITERAL_DAEMON", "ERGOPTI_LITERAL_NATIVE_MODULES" }) do
			assert(ffi.C.unsetenv(name) == 0, "cannot clear stale literal root")
		end
		literal_driver = nil
	end
end
-- `luajit ergopti_hotstrings.lua` may spell the source as "." even when
-- its working directory contains a template delimiter.
if (not literal_driver or literal_driver == "") and SCRIPT_DIR:sub(1, 1) ~= "/"
	and type(jit) == "table" and jit.os == "Linux" then
	local absolute = working_folder() .. "/" .. SCRIPT_DIR
	if absolute:find("[;?]") then SCRIPT_DIR = absolute end
end
if (not literal_driver or literal_driver == "") and SCRIPT_DIR:find("[;?]") then
	-- Direct `luajit path/to/ergopti_hotstrings.lua` is a supported entry
	-- point too.  Give app-owned child entry points the same literal roots.
	local ffi = require("ffi")
	ffi.cdef[[int setenv(const char *, const char *, int);]]
	SHARED_LUA_DIR = shared_tree_of(SCRIPT_DIR)
	assert(ffi.C.setenv("ERGOPTI_LITERAL_DRIVER_ROOT", SCRIPT_DIR, 1) == 0, "cannot export driver root")
	assert(ffi.C.setenv("ERGOPTI_LITERAL_SHARED_ROOT", SHARED_LUA_DIR, 1) == 0, "cannot export shared root")
	assert(ffi.C.setenv("ERGOPTI_LITERAL_DIRECT", "1", 1) == 0, "cannot export source mode")
	literal_driver = SCRIPT_DIR
	literal_direct = true
end
if literal_driver and literal_driver ~= "" then
	local shared = assert(os.getenv("ERGOPTI_LITERAL_SHARED_ROOT"), "literal shared root unavailable")
	assert(loadfile(literal_driver .. "/core/lifecycle/engine/literal_module_loader.lua"))().install(literal_driver, shared, os.getenv("ERGOPTI_RUNTIME_PREFIX"), literal_direct and "direct" or "daemon")
	local ffi = require("ffi")
	ffi.cdef[[int setenv(const char *, const char *, int);]]
	assert(ffi.C.setenv("ERGOPTI_LITERAL_DAEMON", "1", 1) == 0, "cannot export daemon search order")
else
	package.path = SCRIPT_DIR .. "/?.lua;" ..
	               SCRIPT_DIR .. "/hotstrings/engine/?.lua;" ..
	               SHARED_LUA_DIR .. "/?.lua;" ..
	               SHARED_LUA_DIR .. "/?/init.lua;" ..
	               package.path
	-- An installed tree's modules load from the bytecode its installer compiled
	-- (compile time was most of the boot's first 200 ms); a checkout never
	-- reads one. Decided here, before the first application module loads.
	local BytecodePackage = assert(loadfile(SCRIPT_DIR .. "/core/lifecycle/engine/bytecode_package.lua"))()
	package.loaded["core.lifecycle.engine.bytecode_package"] = BytecodePackage
	BytecodePackage.install(SCRIPT_DIR)
end
require("dictionary.engine.word_interpreted").apply() -- before the word engine loads: its traces slowed it

-- Before anything can load WebKit: its collector would otherwise take SIGUSR1,
-- the reload request's signal, and a reload with a WebView open crashed us.
do
	local reserved, reserve_error = require("core.lifecycle.engine.shutdown.signal_handlers").reserve_webkit_gc_signal()
	if not reserved then error(reserve_error, 0) end
	require("core.lifecycle.engine.shutdown.signal_handlers").survive_closed_pipes()
end

-- Before anything can start a process or keep io.popen, os.execute or luv.spawn: host
-- programs get the session's environment back, not the private runtime's search paths.
require("core.process.adapters.host_environment").install()

--- Prints the CLI usage. Deliberately ENGLISH, not translated.
---
--- This runs before the session lock, the logger and i18n.init() — which cannot move
--- earlier, because the config directory it reads the persisted locale from is
--- itself settable with --config. So at this point the user's chosen language is
--- genuinely unknown, and routing the text through i18n would render it in the
--- default locale rather than theirs. Every other pre-i18n surface in this file
--- (the two startup error prints) is English for the same reason.
local function print_usage()
	print("Usage: luajit ergopti_hotstrings.lua [OPTIONS]")
	print("")
	print("  --config <path>     TOML file or directory of definitions.")
	local app_dirs = require("core.fs.engine.app_dirs")
	print("                      Default: ~/" .. app_dirs.linux.config_fallback .. "/" .. app_dirs.linux.folder_name
		.. "/" .. app_dirs.config.hotstrings_dir .. "/")
	print("  --device <path>     evdev device (e.g. /dev/input/event3).")
	print("                      Default: auto-detected.")
	print("  --pointer <path>    Also watch this evdev pointer, even a virtual one.")
	print("  --layout <name>     Keyboard layout: qwerty | azerty.")
	print("                      Default: $XKBLAYOUT, else qwerty.")
	print("  --tray              Enable the system tray icon.")
	print("  --no-grab           Do NOT take an exclusive grab on the device.")
	print("                      Physical keys then reach the application while an")
	print("                      expansion is being typed, which can scramble it.")
	print("                      Use only if the grab misbehaves on your hardware.")
	print("  --dry-run           Log matches without injecting.")
	print("  --verbose           Log at debug level for this run.")
	print("  --help              Show this message.")
end

-- Every external program resolves once in root-owned system folders (and the
-- Nix store on NixOS), never through the user's PATH: an alias or a replacement
-- named ls, rm or mkdir must not change what the daemon runs. Before the first
-- child below (decision-absolute-command-paths).
local SystemCommands = require("core.process.engine.system_commands")
SystemCommands.init(SystemCommands.production_deps())

-- Retain the launcher's lock here, while preventing any later external process
-- from holding it after this daemon stops or crashes.
-- The fatal outcomes that precede the logger sink leave one closed-vocabulary
-- record in bootstrap.log (the Windows file of the same name), besides stderr.
local BootstrapLog = require("core.logger.engine.bootstrap_log")
local lock_protected, lock_error = require("core.lifecycle.engine.shutdown.session_lock").protect()
if not lock_protected then
	io.stderr:write("[session_lock] " .. lock_error .. "\n")
	BootstrapLog.append("session_lock_refused")
	os.exit(78)
end

-- `--help` asks nothing of the session: no logger, no privacy identity. It stays
-- behind the launcher's lock check above, which refuses a corrupt lock marker
-- whatever the arguments are (tests/hardware/core/test_session_lock.py).
-- It used to run after all three, so a start without $USER (a container, `env -i`)
-- refused to even print its usage.
for _, argument in ipairs(arg or {}) do
	if argument == "--help" or argument == "-h" then
		print_usage()
		os.exit(0)
	end
end

-- The builds before the single folder name kept the configuration, the state
-- and the logs in a second folder of each XDG base. They move once, here: before
-- the logger sink opens its folder and before the bootstrap storage is read.
local LegacyFolderMigration = require("settings.engine.migration.legacy_folder_migration")
local legacy_folder_report = LegacyFolderMigration.run()


-- =========================================
-- =========================================
-- ======= 2/ Logger & UTF-8 Shim ==========
-- =========================================
-- =========================================

-- Install the pure-Lua utf8 compatibility shim BEFORE any shared module require.
-- LuaJIT 2.x does not bundle Lua 5.3's utf8 library.
local utf8_compat = require("core.lifecycle.engine.compat.utf8")
if utf8_compat.install() then
	-- Installed — shared modules will now get real utf8 support.
end

local Logger = require("core.logger.engine.shim")
local RuntimeGuard = require("core.lifecycle.engine.runtime_guard")

-- The shared logger core only writes to an injected sink, so install ours before
-- the first Logger.* call. Without this every log line on Linux — including the
-- two fatal errors below — went to a ring buffer and nowhere else.
local LoggerSink = require("core.logger.engine.sink")
-- A privacy admission failure must not let Lua print the unredacted exception.
-- A false durability result remains a successfully admitted stdout-only sink.
local privacy_admitted, privacy_failure, privacy_refusal = pcall(function() return LoggerSink.install(Logger) end)
if not privacy_admitted or privacy_refusal then
	-- Only the sink's own closed wording is repeated ("logger_sink: <letters>"); any
	-- other exception text may carry a path or a name and stays unprinted.
	local cause = tostring(privacy_admitted and privacy_refusal or privacy_failure):match("logger_sink: ([%a%s,:]+)$")
	io.stderr:write("[logger_sink] Privacy initialization refused" .. (cause and (" (" .. cause .. ")") or "")
		.. "; daemon not started.\n")
	BootstrapLog.append("privacy_admission_refused")
	os.exit(1)
end
LegacyFolderMigration.log(Logger, legacy_folder_report)
-- A refused move stops the daemon with a message in the user's language: it
-- must never start on the new, empty folders (fail fast, 2026-12-16).
if #(legacy_folder_report.failures or {}) > 0 then
	LegacyFolderMigration.stop_on_failure(legacy_folder_report, nil, Logger)
	os.exit(1)
end

-- Single source of the driver version (never a re-typed literal).
local Version = require("updater.engine.version")
local LOG = "ergopti_hotstrings"


-- =========================================
-- =========================================
-- ======= 3/ Imports ======================
-- =========================================
-- =========================================

local engine_mod        = require("hotstrings.engine.engine")
local hotstrings_config = require("hotstrings.engine.catalogue.config")
local injector          = require("hotstrings.engine.injector")
local keyboard_layout   = require("layouts.adapters.keyboard_layout")
local MagicKey          = require("hotstrings.engine.magic_key")
local RepeatKey         = require("hotstrings.engine.repeat_key")

-- The user's own modifier chords. Hard require rather than optional: the module
-- has no external dependency, and a shortcut layer that silently fails to load
-- leaves every binding the user made doing nothing with no sign why.
local keyboard_shortcuts = require("shortcuts.engine.keyboard_shortcuts")

-- Battery, network, lock and suspend, for the metrics.
local system_metrics = RuntimeGuard.optional_require("metrics.engine.system.metrics")

-- The typing-speed pill (optional — needs a graphics renderer and a display).
local wpm_widget = RuntimeGuard.optional_require("metrics.ui.wpm.widget")
local wpm_tray_readout = RuntimeGuard.optional_require("metrics.ui.wpm.tray_readout")

-- Desktop notifications (optional — needs notify-send and a session bus). The
-- adapter degrades to a log line on a headless machine, so a missing one is not
-- a reason to refuse to start.
local notifier = RuntimeGuard.optional_require("platform.focus.application_notifier")

-- Preview tooltip (optional — needs lgi and a display; the daemon expands
-- hotstrings perfectly well without one, and a driver whose expansions work
-- must not stop working because it cannot draw a hint about them).
local tooltip_preview = RuntimeGuard.optional_require("core.ui.ui.tooltip.preview")
local llm_overlay = RuntimeGuard.optional_require("core.ui.ui.tooltip.llm")
local dev_finder        = require("hotstrings.engine.device_finder")
local keystats         = require("metrics.engine.keystats")
local keyboard_hook     = require("platform.input.keyboard_hook")
local InputEvent        = require("platform.input.event")
local Monotonic         = require("core.logger.engine.monotonic")
local ManifestReader    = require("menu.engine.manifest_reader")
local ScriptSettings    = require("settings.engine.scope.script_settings")
local Timings           = require("core.timing.engine.timings")
local ScriptActions     = require("shortcuts.engine.script_actions")
local CrashReporter     = require("diagnostics.engine.reports.crash_reporter")
local FocusGuard        = require("metrics.engine.focus_guard")
local privacy_owners = {}
-- The exit status a refused start reports once its owners have unwound: a
-- refusal only a new session or boot can lift (input_access.EXIT_ACCESS) must
-- not become the generic 1 the unit restarts every three seconds.
local startup_refusal_status = nil
local BootProfiler      = require("core.logger.engine.boot_profiler")
local DiagnosticSnapshot = require("diagnostics.engine.reports.snapshot")

-- Optional adapters (may fail to load if deps missing — daemon still runs).
local tray_menu = RuntimeGuard.optional_require("tray.adapters.menu")

-- Event loop adapter (luv when available, pump fallback otherwise).
local event_loop = require("core.events.loop")

-- Menu builder (builds rich submenus from daemon state).
local menu_builder = RuntimeGuard.optional_require("menu.ui.builder.builder")

-- LLM prediction engine (optional — daemon runs without it).
local prediction_engine = RuntimeGuard.optional_require("ai.engine.prediction.engine")

-- Dynamic hotstrings engine (optional — loads personal_info.toml, registers
-- @-tag letter shortcuts and date expansion rules).
local dyn_hotstrings = RuntimeGuard.optional_require("hotstrings.engine.dynamic.manager")

-- Updater engine (optional — checks GitHub releases, downloads and installs updates).
local updater = RuntimeGuard.optional_require("updater.engine.manager")

-- Gestures manager (optional — trackpad/mouse gesture recognition via libinput).
local gestures = RuntimeGuard.optional_require("gestures.engine.manager")

-- Shortcuts manager (optional — wrap symbols, CapsWord, text manipulation).
local shortcuts = RuntimeGuard.optional_require("shortcuts.engine.manager")

-- Window info tracker (optional — provides app_id for keystats per-app stats).
local window_info = RuntimeGuard.optional_require("platform.focus.window_info")

-- Process lifecycle tracker (optional — drives focus-change events on Linux).
local process_lifecycle = RuntimeGuard.optional_require("core.process.adapters.lifecycle")

-- Optional probe, mandatory posture: when AT-SPI cannot load, FocusGuard keeps
-- metrics and text automation closed instead of treating absence as permission.
local secure_field_detector = RuntimeGuard.optional_require("platform.focus.secure_field_detector")

-- WebView manager (optional — GTK/WebKit2GTK window creation for UI apps).
-- Auto-inits on load (probes lgi); windows are created on demand via show().
local webview_manager = RuntimeGuard.optional_require("core.ui.ui.webview_manager")
local input_capture_gate = nil

-- The error window: a logged ERROR can open it (the shared policy decides); a
-- crash is announced by the crash reporter's immediate notification only.
-- Installed before main() so the boot's own errors count; it opens nothing before the event loop runs.
-- A restore of the settings a power cut stopped is undone before any of them is read.
require("updater.engine.config_backup").recover()
-- config.toml's [script] rows (locale, log level, error window) win over the
-- saved values at start, as on Windows: adopted before any of them is read.
require("settings.engine.scope.script_scope").adopt_configured()
require("updater.engine.config_backup").tell_undone()
local ErrorDialog = RuntimeGuard.optional_require("diagnostics.ui.error_dialog")
if ErrorDialog and ErrorDialog.init() then Logger.set_error_observer(ErrorDialog.on_error) end

-- File watchers (optional — inotify-based TOML/.lua hot reload).
-- When luv is present, uses native inotify via luv.new_fs_event();
-- otherwise falls back to mtime polling driven by the event loop.
local file_watchers = RuntimeGuard.optional_require("core.fs.engine.file_watchers")

-- Every owner below may keep a luv handle referenced. They must stop BEFORE
-- event_loop.stop(), otherwise luv.run() waits for the very cleanup that the
-- daemon used to perform only after run() returned.
local TimerScheduler = require("core.events.timer_scheduler")
local ShutdownCoordinator = require("core.lifecycle.engine.shutdown.coordinator")
local shutdown_runtime = prediction_engine and prediction_engine.shutdown_runtime
local shutdown_webviews = webview_manager and webview_manager.shutdown
if webview_manager then
	webview_manager.own_window_key = function(event) return require("diagnostics.ui.report_shortcut").on_key_press(event) end
end
local runtime_shutdown_ack = not prediction_engine
local shutdown = ShutdownCoordinator.new({
	pre_wait = {
		{
			name = "local reload control",
			stop = function()
				return not privacy_owners.driver_control or privacy_owners.driver_control:stop() == true
			end,
		},
		{
			name = "field run session",
			stop = function()
				return not privacy_owners.field_run or privacy_owners.field_run:stop() == true
			end,
		},
		{
			name = "tray action authority",
			stop = function()
				return not privacy_owners.menu_rebuild or privacy_owners.menu_rebuild.stop() == true
			end,
		},
		{
			-- A quit switches to the pause layout first; the exit waits for it.
			name = "pause layout switch",
			stop = function()
				local switch = package.loaded["layouts.engine.emulation.pause_layout_switch"]
				return not switch or not switch.is_initialised() or switch.is_settled()
			end,
			when_settled = function(callback)
				local switch = package.loaded["layouts.engine.emulation.pause_layout_switch"]
				if not switch or not switch.is_initialised() then callback(); return true end
				switch.when_settled(callback)
				return true
			end,
		},
		{
			name = "cursor-display window operations",
			stop = function()
				return not gestures or gestures.stop_window_switches() == true
			end,
			when_settled = function(callback)
				if not gestures then callback(); return true end
				return gestures.when_window_switches_settled(callback)
			end,
		},
		{
			name = "user programs",
			stop = function()
				return not gestures or gestures.stop_programs() == true
			end,
			when_settled = function(callback)
				if not gestures then callback(); return true end
				return gestures.when_programs_settled(callback)
			end,
		},
		{
			name = "app-owned Ollama runtime",
			wait_for_ack = true,
			stop = function()
				local acknowledged = not prediction_engine or shutdown_runtime() == true
				if acknowledged then runtime_shutdown_ack = true end
				return acknowledged
			end,
		},
		{
			name = "programmable hotstrings",
			wait_for_ack = true,
			stop = function()
				return not dyn_hotstrings or dyn_hotstrings.stop_user_code() == true
			end,
		},
		{
			name = "updater background checks",
			stop = function()
				if updater and type(updater.stop_background_checks) == "function" then
					updater.stop_background_checks()
				end
				if updater and type(updater.cancel_update) == "function" then
					updater.cancel_update()
				end
			end,
		},
		{
			name = "daily rates",
			stop = function() require("hotstrings.engine.expander.daily_rates").stop() end,
		},
		{
			name = "LLM prediction request",
			stop = function()
				if prediction_engine and type(prediction_engine.cancel) == "function" then
					prediction_engine.cancel()
				end
			end,
		},
		{
			name = "screen capture cleanup",
			wait_for_ack = true,
			stop = function()
				local owner = package.loaded["platform.system.screen_capture"]
				return not owner or owner.shutdown() == true
			end,
		},
		{
			name = "layout install and activation helpers",
			wait_for_ack = true,
			stop = (function()
				-- Public replacements cannot acknowledge an already captured helper.
				local resolved, registry, stop
				return function()
					if not resolved then
						resolved = true
						registry = package.loaded["layouts.engine.registry.registry"]
						stop = registry and registry.shutdown
					end
					return not registry or stop() == true
				end
			end)(),
		},
		{
			name = "local API discovery",
			wait_for_ack = true,
			stop = function()
				local servers = package.loaded["ai.engine.local_servers.local_servers"]
				if servers and servers.shutdown() ~= true then
					Logger.warn("shutdown", "Local API discovery still owns native cleanup debt.")
					return false
				end
				return true
			end,
		},
		{
			name = "AI agent tools",
			wait_for_ack = true,
			stop = ShutdownCoordinator.stop_when_loaded(package.loaded, "ai.engine.agent.connectors"),
		},
		{
			name = "desktop launch confirmations",
			wait_for_ack = true,
			stop = ShutdownCoordinator.stop_when_loaded(package.loaded, "apps.adapters.desktop_opener"),
		},
		{
			name = "AI agent learning",
			stop = function() require("ai.engine.agent.learning").flush() end,
		},
		{
			name = "LLM model download",
			stop = function()
				if prediction_engine and type(prediction_engine.cancel_model_download) == "function" then
					prediction_engine.cancel_model_download()
				end
			end,
		},
		{
			name = "API key migration",
			stop = function()
				local migration = package.loaded["ai.engine.settings.api_key_migration"]
				return not migration or migration.shutdown() == true
			end,
		},
		{
			-- The runtime stop above already ended the chain; this releases its ports.
			name = "LLM model warmup",
			stop = function() return require("ai.engine.local_servers.warmup").shutdown() end,
		},
		{
			name = "AI selection capture",
			wait_for_ack = true,
			stop = function()
				return not privacy_owners.selection or privacy_owners.selection.stop() == true
			end,
		},
		{
			-- Before the final flush, so an open capture interval ends in it, as on Windows.
			name = "capture presence interval",
			stop = function()
				require("metrics.engine.system.topology_metrics").daemon_stop()
				return true
			end,
		},
		{
			name = "metrics SQLite flush",
			wait_for_ack = true,
			stop = function() return keystats.stop() == true end,
		},
		{
			name = "privacy context capture",
			wait_for_ack = true,
			stop = function()
				return not privacy_owners.context or privacy_owners.context.stop() == true
			end,
		},
		{
			name = "accessible focus watch",
			wait_for_ack = true,
			stop = function()
				return not privacy_owners.watch or privacy_owners.watch.stop() == true
			end,
		},
		{
			name = "file watchers",
			wait_for_ack = true,
			stop = function()
				if file_watchers and type(file_watchers.stop) == "function" then return file_watchers.stop() == true end
				return true
			end,
		},
		{
			-- Started at boot on GNOME and KDE Wayland only; a no-op elsewhere.
			name = "compositor focus source",
			wait_for_ack = true,
			stop = function()
				if window_info and type(window_info.stop_compositor_focus) == "function" then
					return window_info.stop_compositor_focus() == true
				end
				return true
			end,
		},
		{
			-- Writes what is left of it, encrypted, before the loop ends.
			name = "clipboard history",
			stop = function()
				local history = package.loaded["clipboard.engine.history_owner"]
				if history then history.stop() end
			end,
		},
		{
			-- Started by the tap-hold manager on Wayland only; absent elsewhere.
			name = "Wayland clipboard watch",
			stop = function()
				local counter = package.loaded["clipboard.adapters.wayland_selection_counter"]
				if counter then counter.stop() end
			end,
		},
		-- Before the hook goes: a waiting sequence ends and its timers go stale.
		{ name = "shortcut sequences", stop = function()
			local sequences = package.loaded["shortcuts.engine.sequences"]
			return sequences == nil or sequences.stop() ~= false
		end },
		{
			name = "process lifecycle",
			stop = function()
				if process_lifecycle and type(process_lifecycle.stop) == "function" then process_lifecycle.stop() end
			end,
		},
		{
			name = "tooltip preview",
			wait_for_ack = true,
			stop = (function()
				local owner = tooltip_preview
				local destroy = owner and owner.destroy
				return function()
					return not owner or (type(destroy) == "function" and destroy() == true)
				end
			end)(),
		},
		{
			name = "gesture reader",
			wait_for_ack = true,
			stop = function()
				return not (gestures and type(gestures.stop_reading) == "function") or gestures.stop_reading() == true
			end,
		},
		{
			name = "webview manager",
			wait_for_ack = true,
			stop = function()
				-- The known download session must publish cancellation and retire
				-- before its native host disappears during pending HTTP cleanup.
				if not runtime_shutdown_ack then return false end
				if type(shutdown_webviews) == "function" then return shutdown_webviews() == true end
				return true
			end,
		},
		{
			name = "managed HTTP transports",
			wait_for_ack = true,
			stop = ShutdownCoordinator.stop_when_loaded(package.loaded, "core.network.adapters.http_client"),
		},
		{
			name = "input capture gate",
			stop = function()
				if input_capture_gate and type(input_capture_gate.release_all) == "function" then
					input_capture_gate.release_all()
				end
			end,
		},
		{
			name = "timer scheduler",
			wait_for_ack = true,
			stop = TimerScheduler.cancelAll,
		},
	},
	final_wait = {
		{ name = "signal handlers", stop = function()
			return not privacy_owners.signals_stop or privacy_owners.signals_stop() == true
		end },
	},
	keyboard_hook = keyboard_hook,
	event_loop = event_loop,
})


-- =========================================
-- =========================================
-- ======= 4/ Constants ====================
-- =========================================
-- =========================================

-- Default hotstring data location (XDG-compliant user config).
-- How many periodic ticks between metric flushes. The periodic callback runs
-- four times a second (periodSec = 0.25 below), and the cross-driver ingest
-- cadence is common/core/timing/data/constants.toml [keystats] ingest_tick_ms —
-- what Windows uses as INGEST_TICK_MS and macOS as INGEST_TICK_SEC. Derived
-- rather than written as a literal so a change to the canon moves all three.
local PERIODIC_TICK_MS   = 250
local FLUSH_EVERY_TICKS  = math.max(1,
	math.floor(Timings.ms("keystats", "ingest_tick_ms") / PERIODIC_TICK_MS))

local DEFAULT_CONFIG_DIR = require("settings.engine.paths").config("hotstrings")

-- Terminator catalogue: shared between Linux and macOS.
local terminators_mod = (function()
	local ok, mod = pcall(require, "layouts.engine.layers.terminators")
	if ok and mod then return mod end
	Logger.error(LOG, "shared layouts.engine.layers.terminators failed to load (%s).", tostring(mod))
	error("ergopti_plus: shared layouts.engine.layers.terminators is required but failed to load")
end)()


-- =========================================
-- =========================================
-- ======= 5/ CLI Argument Parser ==========
-- =========================================
-- =========================================

local function parse_args()
	local default_layout = (os.getenv("XKBLAYOUT") or ""):lower()
	if default_layout ~= "azerty" then default_layout = "qwerty" end

	local opts = {
		layout  = default_layout,
		dry_run = false,
		verbose = false,
		tray    = false,
		-- Grab the device by default. Observe mode lets every physical keystroke
		-- reach the application while the daemon is mid-expansion, which is the
		-- "abcd" -> "acd" corruption: the user's next keys interleave with the
		-- synthetic backspaces. --no-grab is the escape hatch, not the default,
		-- because the default has to be the correct behavior.
		grab    = true,
	}
	local i = 1
	while i <= #arg do
		local a = arg[i]
		if a == "--config" or a == "--device" or a == "--pointer" or a == "--layout" or a == "--keymap" then
			if type(arg[i + 1]) ~= "string" or arg[i + 1] == "" or arg[i + 1]:match("^%-%-") then
				error("Missing value for " .. a, 0)
			end
		end
		if     a == "--dry-run"               then opts.dry_run = true
		elseif a == "--verbose" or a == "-v"  then opts.verbose = true
		elseif a == "--tray"                  then opts.tray    = true
		elseif a == "--no-grab"               then opts.grab    = false
		elseif a == "--config"  and arg[i+1]  then i = i + 1; opts.config = arg[i]
		elseif a == "--device"  and arg[i+1]  then i = i + 1; opts.device = arg[i]
		elseif a == "--pointer" and arg[i+1]  then i = i + 1; opts.pointer = arg[i]
		elseif a == "--layout"  and arg[i+1]  then i = i + 1; opts.layout = arg[i]
		elseif a == "--keymap"  and arg[i+1]  then i = i + 1; opts.keymap = arg[i]
		else
			Logger.warn(LOG, "Unknown argument '%s' — ignored.", tostring(a))
		end
		i = i + 1
	end
	return opts
end

-- =========================================
-- =========================================
-- ======= 6/ Config Resolution ============
-- =========================================
-- =========================================

local function resolve_config_path(config_path)
	if type(config_path) == "string" and config_path ~= "" then
		return config_path
	end
	-- Inspect directory metadata without opening a FIFO or other special file.
	-- Only proven absence permits falling back to the bundled catalogue.
	local function is_directory(path)
		local stat, _, code = require("luv").fs_stat(path)
		if stat then
			if stat.type ~= "directory" then error("Hotstring catalogue path is not a directory", 0) end
			return true
		end
		if code == "ENOENT" then return false end
		error("Hotstring catalogue directory inspection failed: " .. tostring(code), 0)
	end
	-- Keep the optional personal location even when absent. The config loader
	-- always loads the bundled catalogue separately, and this path must remain
	-- stable if the user creates their folder during this daemon session.
	is_directory(DEFAULT_CONFIG_DIR)
	return DEFAULT_CONFIG_DIR
end

--- Reloads the hotstring catalogue in this process. This is not the Reload
--- command (see perform_reload): it serves a change that touches the catalogue
--- alone, such as a new magic key.
--- @param trigger string What asked for the reload, for the log line.
--- @return boolean reloaded
--- @return string|nil why "postponed" or "failed" when not reloaded.
local function reload_hotstrings(trigger)
	if gestures and gestures.stop_window_switches() ~= true then
		Logger.warn(LOG, "Reload postponed while a window operation owns native cleanup debt.")
		return false, "postponed"
	end
	if gestures and gestures.stop_programs() ~= true then
		Logger.warn(LOG, "Reload postponed while a user program owns native cleanup debt.")
		return false, "postponed"
	end
	if gestures then gestures.set_program_paused(false); gestures.set_window_switch_paused(false) end
	Logger.info(LOG, "Catalogue reload requested by %s — reloading hotstring config…", trigger)
	local reloaded, why = require("core.lifecycle.engine.reload.outcome").run(function() return hotstrings_config.reload() end)
	if reloaded then
		-- A Reload click on an older tray tree now joins this reload.
		local rebuild = privacy_owners.menu_rebuild
		if rebuild then rebuild.note_reload() end
	end
	return reloaded, why
end

--- Shows « Rechargement… »: every daemon restart takes seconds before the new
--- tray answers, and the click otherwise looks ignored.
--- @return boolean shown Whether the notifier accepted the notice.
local function announce_reload()
	return require("platform.system.notifier").send(require("core.i18n.engine.i18n").get("menu.reloading"),
		{ level = "info" })
end

--- Starts the release the updater just installed in place of this daemon: an
--- update from the menu or the update-check window, or a release chosen in the
--- Versions window.
--- @param paused boolean The live script controller state.
--- @return boolean started Whether systemd or the relay took the restart over.
local function restart_on_installed_release(paused)
	local launch_args = {}
	for index = 1, #arg do launch_args[index] = arg[index] end
	local root = updater.installed_root()
	local how = require("updater.engine.restarter").restart({
		wrapper = updater.installed_launcher(),
		args = launch_args,
		paused = paused,
		-- The previous installation returns unless the new daemon reports ready.
		successor = root and { root = root } or nil,
	})
	-- The About row's « restart to finish » and the Versions window restart here.
	if how ~= nil then
		local announced, err = pcall(announce_reload)
		if not announced then Logger.warn(LOG, "Reload notification failed: %s.", tostring(err)) end
	end
	if how == "relay" then shutdown.request("update installed") end
	return how ~= nil
end

--- Restarts the daemon on the same installation, for a configuration every
--- module reads at start (the setup wizard's, a restored backup).
--- @param reason string
--- @param paused boolean The live script controller state.
--- @return boolean started
local function restart_daemon(reason, paused)
	local launch_args = {}
	for index = 1, #arg do launch_args[index] = arg[index] end
	local how = require("core.lifecycle.engine.reload.daemon_restart").restart({ reason = reason, args = launch_args, paused = paused })
	if how == "relay" then shutdown.request(reason) end
	return how ~= nil
end

--- The Reload command, as on the other drivers: the daemon restarts, so every
--- module reads config.toml again (core/lifecycle/engine/reload/restart.lua). The restart
--- cannot name its successor, so the local control writes a pending record
--- that the successor claims (core/lifecycle/engine/driver_control.lua). The successor also
--- inherits the live pause (core/lifecycle/engine/reload/restart_pause.lua): main() installs its
--- script controller before any Reload trigger can fire.
privacy_owners.restart = function(reason) return restart_daemon(reason, privacy_owners.script_actions.is_paused()) end
-- A restored backup replaces the settings every module read when it started
require("metrics.engine.transfer.host").set_restart(privacy_owners.restart)
local perform_reload, reload_in_flight, abandon_reload = require("core.lifecycle.engine.reload.restart").new({ gestures = gestures,
	restart = privacy_owners.restart,
	cancel = function() return require("core.lifecycle.engine.reload.daemon_restart").cancel() end,
	announce = announce_reload })
privacy_owners.reload_in_flight = reload_in_flight
if ErrorDialog then ErrorDialog.shutdown_requested = shutdown.is_requested end


--- Emits facts prepared before capture only after actual driver readiness.
---
--- A probe failure is reported and does not stop the daemon: the snapshot
--- describes the configured driver, it is not a precondition of one.
--- @param boot_ms number Frozen completed boot duration.
--- @param opts table Parsed CLI options.
--- @param i18n_mod table|nil Loaded i18n module, for the UI locale.
--- @param prepared function|nil One-shot cached environment emitter.
local function emit_diagnostic_snapshot(boot_ms, opts, i18n_mod, prepared)
	if type(prepared) ~= "function" then return end
	local ok, err = pcall(function()
		local enabled, total = 0, 0
		for id in pairs(hotstrings_config.get_categories() or {}) do
			total = total + 1
			if hotstrings_config.is_group_enabled(id) then enabled = enabled + 1 end
		end
		prepared({
			boot_ms          = boot_ms,
			locale           = i18n_mod and i18n_mod.get_locale() or nil,
			-- The layout the session loaded, as macOS reports its input source;
			-- opts.layout is only the physical family (qwerty or azerty).
			keyboard_layout  = keyboard_layout.layout_name(),
			log_level        = ScriptSettings.current(),
			features_enabled = enabled,
			features_total   = total,
		})
	end)
	if not ok then
		Logger.error(LOG, "Diagnostic snapshot could not be collected: %s.", tostring(err))
	end
end


--- The user's Quit (tray row, shortcut, gesture): refused for the same causes as on
--- macOS (core/lifecycle/engine/shutdown/quit_request.lua).
--- Held in privacy_owners: main() already sits at LuaJIT's 60-upvalue limit.
privacy_owners.tray_quit = require("core.lifecycle.engine.shutdown.quit_request").new({
	shutdown = shutdown,
	reload_in_flight = reload_in_flight,
	abandon_reload = abandon_reload,
	writer_active = function() return require("settings.engine.scope.registry").pending() end,
	publication_pending = function() return hotstrings_config.publication_pending() end,
	apply_pause_layout = function() require("layouts.engine.emulation.pause_layout_switch").quit_safely() end,
	report_update_quit = function(reason) require("updater.engine.boot_ready").report_quit(reason) end,
	schedule = function(seconds, callback)
		return TimerScheduler.after(seconds, callback).armed == true
	end,
	now = function() return require("luv").hrtime() / 1e9 end,
	timeout = Timings.ms("ui", "user_quit_deadline_ms") / 1000,
	poll = 0.25,
	notify_refused = function() require("menu.ui.builder.feature_notice").quit_refused(require("core.i18n.engine.i18n").get) end,
})

--- A Quit from a shortcut, a gesture or the degraded tray row: the owner tells
--- the user of a refusal that comes after the call returned, this of one that
--- comes at once, as the tray row (menu/ui/builder/quit.lua) and Windows' quit
--- admission do (NUI-001).
privacy_owners.user_quit = require("core.lifecycle.engine.shutdown.quit_request").notifying(privacy_owners.tray_quit,
	function() require("menu.ui.builder.feature_notice").quit_refused(require("core.i18n.engine.i18n").get) end)


-- =========================================
-- =========================================
-- ======= 7/ Signal Handler Setup =========
-- =========================================
-- =========================================

local function install_signal_handlers()
	local signals = require("core.lifecycle.engine.shutdown.signal_handlers")
	privacy_owners.signals_stop = signals.stop
	local function on_term(sig)
		pcall(Logger.info, LOG, "Signal %d received — shutting down…", sig)
		-- A logout, a second launch's restart or a service stop during an update's
		-- ready wait or probation is no failed start: the watcher keeps the update
		-- instead of starting the previous daemon, as the macOS shutdown callback
		-- reports a quit for any termination that is not a reload.
		if not shutdown.is_requested() then
			local reported, report_err = pcall(require("updater.engine.boot_ready").report_quit, "signal " .. tostring(sig))
			if not reported then pcall(Logger.error, LOG, "The update watcher could not be told of the signal: %s.", tostring(report_err)) end
		end
		shutdown.request("signal " .. tostring(sig))
		-- Native retirement may still be pending after request() returns.
		-- Output closes only in the normal clean-exit path after all ACKs.
	end
	return signals.start({
		on_term = on_term,
		on_hup = function()
			if not shutdown.is_requested() then perform_reload("SIGHUP") end
		end,
		-- The local reload control rings here; its session checks the token.
		on_usr1 = function()
			if shutdown.is_requested() then return end
			if privacy_owners.driver_control then
				privacy_owners.driver_control:handle()
			else
				Logger.warn(LOG, "Reload control rang, but the local reload control is not running.")
			end
		end,
	})
end


-- =========================================
-- =========================================
-- ======= 8/ Main Daemon Loop =============
-- =========================================
-- =========================================

local function main()
	-- Stopped by the boot guard while the modules loaded.
	collectgarbage("restart")
	-- Keep main within older LuaJIT's 60-upvalue budget; these dependencies remain mandatory.
	local UserHotstringRuntime = require("hotstrings.engine.user_hotstring_runtime")
	local PreviewSettings = require("hotstrings.engine.preview_settings")
	local ExpansionDelay = require("hotstrings.engine.expansion_delay")
	local InputCaptureGate = require("platform.input.capture_gate")
	-- What a committed expansion leaves behind, action entries included.
	local CommitFollowup = require("hotstrings.engine.expander.commit_followup")
	-- How many candidates the preview asks the engine for. The panel itself caps
	-- the rows it draws; this cap is about the WORK — the enumeration runs on
	-- every keystroke, and a bucket for a common tail character holds hundreds of
	-- mappings. Slightly above the panel's own limit so it never shows fewer than
	-- it could. A main() local, not a file-scope one, for the upvalue budget.
	local PREVIEW_MAX_CANDIDATES = 8
	local opts = parse_args()

	-- A start outside launch.sh (AppRun, Nix wrapper, manual luajit) holds no lock
	-- yet; a second keyboard grab next to a running daemon is refused here.
	local lock_acquired, lock_refusal, lock_contended = require("core.lifecycle.engine.shutdown.session_lock").acquire()
	if not lock_acquired then
		io.stderr:write("[session_lock] " .. lock_refusal .. "\n")
		BootstrapLog.append(lock_contended and "second_instance_yielded" or "session_lock_refused")
		os.exit(lock_contended and 75 or 78)
	end

	-- Restore the user's durable preference before the first line. --verbose is a
	-- one-run override: diagnostic output must not rewrite that preference.
	ScriptSettings.apply(opts.verbose and "DEBUG" or nil)

	Logger.start(LOG, "Ergopti hotstrings daemon starting (version %s, pid %s)…",
		Version.VERSION, DiagnosticSnapshot.pid() or "unknown")
	BootProfiler.begin()
	require("core.lifecycle.engine.bytecode_package").report(function(fmt, ...) Logger.info(LOG, fmt, ...) end,
		function(fmt, ...) Logger.warn(LOG, fmt, ...) end)
	-- The options decide half of what follows (grab, tray, device pinning), and a
	-- user log has no other record of how the unit was launched.
	Logger.info(LOG, "Launch options: grab=%s tray=%s dry_run=%s verbose=%s device=%s input_family=%s keymap=%s config=%s.",
		tostring(opts.grab), tostring(opts.tray), tostring(opts.dry_run), tostring(opts.verbose),
		opts.device and "pinned" or "auto", tostring(opts.layout),
		opts.keymap and "override" or "server", opts.config and "custom" or "default")
	-- Resolved here so a launcher root naming another clone stops the boot
	-- (core/lifecycle/engine/dev_source.lua) before any watcher or restart relies on it.
	do
		local DevSource = require("core.lifecycle.engine.dev_source")
		local dev_root = DevSource.root()
		if dev_root then
			Logger.info(LOG, "Developer source mode; Lua runs from %s%s.", dev_root, DevSource.DRIVER_SUBPATH)
		end
	end

	if opts.dry_run then
		Logger.info(LOG, "Dry-run mode: matches will be logged but not injected.")
	end

	BootProfiler.stage("config")
	require("core.text.engine.toml_codec.writer").set_sparse_defaults(
		require("settings.engine.paths").config("config.toml"), require("menu.engine.manifest_reader"))
	require("core.text.engine.toml_codec.writer").set_case_twin_reporter(function(message, admission)
		local notifier = require("platform.system.notifier")
		if admission ~= nil then
			local called, current = pcall(admission)
			if not called or current ~= true then return false end
		end
		return notifier.send(message, { level = "error" })
	end, function(callback) TimerScheduler.after(0, callback) end)
	-- 7.9) Stages a killed or crashed Ergopti process left beside the settings
	-- (storage.json and the TOML files) are removed before anything writes
	-- there; a foreign file is never touched (CFD-1, core/lifecycle/engine/stage_owner.lua).
	require("core.lifecycle.engine.stage_owner").reap_settings()
	-- 8.0) Version config.toml before anything reads or writes it: the gesture
	-- and shortcut managers below load the migrated file, and a file the wizard
	-- creates carries this build's version. A file this build cannot version (a
	-- newer schema, a failed migration) stays untouched and every write to it is
	-- refused for the session (common/settings/engine/migration/migrate.lua,
	-- docs/adr/009-config-versioning.md). Required here, not at the top: main()
	-- sits near LuaJIT's upvalue limit.
	do
		local migration = require("settings.engine.migration.migrate").boot({
			path          = require("settings.engine.paths").config("config.toml"),
			driver        = "linux",
			registry_path = require("core.fs.engine.paths").shared(require("settings.engine.migration.migrate").REGISTRY_PATH),
			-- The v22 step moves the switch, the timings and [mod_combos] out of the
			-- tap_hold.toml beside config.toml, once (maintainer decision 2026-11-11).
			companions    = { [require("tap_hold.engine.shared_file").FILE_NAME] =
				require("settings.engine.paths").config(require("tap_hold.engine.shared_file").FILE_NAME) },
		})
		-- A newer file stays read-only for the session: tell the user why their
		-- changes do not stick. Block-local, as main() is near the upvalue limit.
		local notice = require("settings.engine.migration.migrate").read_only_notice_key(migration)
		local notice_i18n = notice and RuntimeGuard.optional_require("core.i18n.engine.i18n")
		if notice and notifier and notice_i18n then
			notifier.send(notice_i18n.get(notice), { level = "warning" })
		elseif notice then
			Logger.error(LOG, "The newer-configuration notice was not shown: no notifier or translations.")
		end
	end
	-- Hotstring choices earlier builds kept in storage.json become config.toml
	-- leaves once, before any hotstring owner reads them: the canonical readers
	-- resolve absence to off, which would silence an updated install.
	require("hotstrings.engine.legacy_hotstring_storage").import({
		path     = require("settings.engine.paths").config("config.toml"),
		storage  = require("core.fs.adapters.storage"),
		families = dyn_hotstrings and dyn_hotstrings.RULE_FAMILIES or {},
	})
	-- The exclusion lists name applications by WM class now, not by the X11
	-- process name (ADD-3): converted once, before any list owner reads them.
	require("core.lifecycle.engine.app_identity_migration").run()

	-- Pasted payloads carry x-kde-passwordManagerHint, so clipboard managers
	-- leave them out of their history (clipboard/adapters/clipboard.lua).
	require("clipboard.adapters.clipboard").arm_transient_hint()

	-- 8.1) Initialize the hotstring engine.
	local engine = engine_mod.new()
	require("hotstrings.engine.matcher.quiet_typing").install(function() return MagicKey.get() end)
	-- The last word typed starts a new hotstring when nothing else does.
	require("hotstrings.ui.hotstring_editor.opening").init(engine)
	-- The AI's own typing context, fed by this engine's edits and read by the
	-- prediction engine; it outlives the word buffer's resets (ai/engine/api/context.lua).
	engine:attach_ai_context(require("ai.engine.api.context").new({
		is_active = function() return prediction_engine ~= nil and prediction_engine.is_enabled() end,
	}))

	-- 8.2) Initialize hotstrings_config and load all mappings.
	local config_path = resolve_config_path(opts.config)
	-- Forward-declared so hotstrings_config can call it: the menu is built much
	-- later (section 8.9), and a `local` declared after this closure would be
	-- captured as a nil global instead — the trap this repo has hit three times.
	local rebuild_tray_menu = nil

	-- « Leave my text alone »: the action and the menu row share one switch.
	require("hotstrings.engine.matcher.quiet_typing").follow(function(on)
		local notice = require("core.i18n.engine.i18n").get(on and "notify.leave_text_alone_on" or "notify.leave_text_alone_off")
		if notifier then notifier.send(notice, { level = "info", transient = true }) end
		if rebuild_tray_menu then rebuild_tray_menu() end
	end)
	-- Another emulated layout by a key, a gesture or a shortcut.
	local EmulationPreferences = require("layouts.engine.registry.emulation_preferences")
	require("layouts.engine.emulation.switch").install({
		settings = EmulationPreferences.settings, choose = EmulationPreferences.choose,
		registry = require("layouts.engine.registry.registry"), emulation = require("layouts.engine.registry.emulation"),
		read = require("core.fs.adapters.file_system").read, shared = require("core.fs.engine.paths").shared,
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		notify = function(text, level) if notifier then notifier.send(text, { level = level, transient = true }) end end,
		redraw = function() if rebuild_tray_menu then rebuild_tray_menu() end end,
	})

	-- The rebuild is what makes a toggle visible. Without it the menu was drawn
	-- once at startup and only ever redrawn by the updater's callback, so every
	-- category the user enabled or disabled kept its old checkmark until restart.
	hotstrings_config.init(engine, config_path, function()
		-- A catalogue reload follows a configuration change: the dictionary layer
		-- reads its switches and languages again.
		require("dictionary.engine.dictionary_layer").on_config_changed("hotstring catalogue reload")
		require("hotstrings.engine.dynamic.typography.typography_settings").refresh("hotstring catalogue reload")
		if rebuild_tray_menu then rebuild_tray_menu() end
	end)
	-- The delays of earlier builds are absolute; the file now stores them as offsets
	-- of the base expansion delay. They already apply as they were: this rewrites them.
	hotstrings_config.migrate_legacy_delays()
	-- The magic key's default follows the layout that types (« ù » on AZERTY,
	-- « ; » on QWERTY): latched now, from the session keymap read ahead of the
	-- output layout below, because the catalogue and the dynamic rules bake the
	-- key in right after.
	if not keyboard_layout.refresh(opts.keymap) then
		Logger.warn(LOG, "Layout unresolved — the magic key keeps the manifest default.")
	end
	MagicKey.resolve_session_default()
	if hotstrings_config.set_magic_key(MagicKey.get(), MagicKey.marker()) ~= true then
		error("The configured magic key cannot be applied to the hotstring catalogue.")
	end

	-- Dynamic hotstrings come up BEFORE the catalogue is loaded, not after, because
	-- the prefix expansions they build from personal_info.toml are part of what
	-- load_all() assembles. Initializing them afterwards would need a second full
	-- load — magickey.toml alone is 305 KB — to pick the mappings up.
	--
	-- The magic key is declared once, in the shared feature manifest, and every
	-- driver reads it from there. Linux used to hardcode a backslash while the
	-- manifest, both other drivers, the shared engine and the onboarding page all
	-- say "★" — so the @-tag expansions were the only feature in the product
	-- listening for a different key, and the personal-info editor told the user so.
	-- Through MagicKey, not the manifest default: the default is what ships, and
	-- reading it here would ignore a key the user chose from the menu.
	if dyn_hotstrings then
		dyn_hotstrings.init({ trigger_char = MagicKey.get() })
		Logger.info(LOG, "Dynamic hotstrings initialized (%d rule(s)).",
			dyn_hotstrings.get_rules_count())

		-- Rebuilt on every load rather than cached: the user can edit
		-- personal_info.toml or switch a prefix family off, and either has to change
		-- what the engine holds. The gate is read here and not at match time because
		-- the ordinary matcher knows nothing about dynamic families.
		hotstrings_config.set_extra_mappings_provider(function()
			return dyn_hotstrings.prefix_mappings()
		end)
	end

	local mapping_count, committed, _, receipt = hotstrings_config.load_all(nil, true)
	-- What a reload request claimed by this process answers for its own boot.
	local boot_catalogue_complete = committed == true and type(receipt) == "table" and receipt.complete == true
	if committed ~= true then
		Logger.warn(LOG, "The startup hotstring catalogue is unavailable; unrelated app features continue.")
	elseif type(receipt) ~= "table" or receipt.complete ~= true then
		local personal_unavailable = false
		if type(receipt) == "table" and type(receipt.unavailable) == "table" then
			for _, source in ipairs(receipt.unavailable) do
				if source == "personal-sources" then personal_unavailable = true end
			end
		end
		if personal_unavailable then
			Logger.warn(LOG, "Some hotstring sources are unavailable; %d available mapping(s) loaded.", mapping_count)
		else
			Logger.warn(LOG, "Common autocorrection is unavailable; %d unrelated hotstring mapping(s) loaded.", mapping_count)
		end
	else
		Logger.info(LOG, "%d hotstring mapping(s) loaded (%d parse error(s)).",
			mapping_count, hotstrings_config.parse_error_count())
	end
	BootProfiler.stage_done("config", string.format("%d mapping(s), %d parse error(s), log level %s",
		mapping_count, hotstrings_config.parse_error_count(), ScriptSettings.current()))

	-- 8.3) Initialize the full keystats.
	BootProfiler.stage("keystats")
	-- Its background tasks (ledger export, text migration) wait for the loop.
	local metrics_initialized = keystats.init({ defer = event_loop.defer, persistent_sqlite = true })
	if metrics_initialized == false and notifier then
		local notice_i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n")
		if notice_i18n then
			pcall(function() notifier.send(notice_i18n.get("dialog.metrics.storage_unavailable"), { level = "warning" }) end)
		end
	end
	BootProfiler.stage_done("keystats")

	-- 8.4) Resolve the input device.
	BootProfiler.stage("input device")
	local device = opts.device
	if not device then
		device = dev_finder.find_keyboard()
	end
	-- Before the hook takes its first pointer snapshot.
	if opts.pointer then dev_finder.pin_pointer(opts.pointer) end
	local InputAccess = require("platform.input.access")
	-- The launcher could not set up the input groups because a program is
	-- missing: say which one before the device error that follows from it.
	local missing_program = InputAccess.missing_program()
	if missing_program then
		Logger.error(LOG, "Input permission setup needs %s, which is not installed.", missing_program)
		os.exit(InputAccess.report({ i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n"),
			notifier = notifier, tray = opts.tray and tray_menu or nil, program = missing_program,
			body_key = InputAccess.MISSING_PROGRAM_BODY_KEY },
			"missing program " .. missing_program))
	end
	if not device then
		Logger.error(LOG, "No keyboard device found. Specify one with --device.")
		print("Error: no keyboard device detected. Specify one with --device.")
		-- A sandbox that hides /dev/input looks like this: with --tray the icon
		-- still names the problem instead of the app vanishing.
		if opts.tray and tray_menu then
			InputAccess.report({ i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n"), notifier = notifier,
				tray = tray_menu, body_key = InputAccess.NO_DEVICE_BODY_KEY }, "no keyboard device detected")
		end
		os.exit(1)
	end
	-- Found but unreadable is the first launch after install.sh: the input group
	-- it granted only applies from the next session. Say so on screen — the
	-- console line below used to be the only trace — and exit with a status
	-- the unit does not retry, since only a new session can fix it.
	if InputAccess.is_denied(device) then
		Logger.error(LOG, "Keyboard device %s exists but this session may not read it.", device)
		os.exit(InputAccess.report({ i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n"), notifier = notifier,
			tray = opts.tray and tray_menu or nil },
			device .. " is not readable (the input group applies from the next session)"))
	end
	Logger.info(LOG, "Using device: %s.", device)
	BootProfiler.stage_done("input device", opts.device and "pinned by --device" or "auto-detected")
	-- 8.5 to 8.8 had no stage: the boot summary left their time between two
	-- stages, unattributed (about 170 ms in a measured X11 session).
	BootProfiler.stage("callbacks")

	-- Focused app id, cached off the input path by the process_lifecycle
	-- onFocusChange callback (see 8.12). Declared BEFORE on_char so on_char
	-- captures it as an upvalue — otherwise on_char would read a never-assigned
	-- global that stays nil, silently disabling password-app suppression.
	local _cached_app_id = nil
	-- The focused window as the compositor poll alone names it (never the
	-- accessibility context): the window mode's policy reads it, since a
	-- window without a field verdict has no joined context to name it.
	local _polled_window = { app = nil, title = nil }
	-- Whether the last input was a navigation the user made (Tab, Shift+Tab,
	-- Return, or a click that starts a word): a focus change that follows one
	-- lands in the next field, a word start; one that follows a letter is a
	-- retitle of the same window and keeps the run mid-word.
	local _navigation = { last = false }
	-- Whether the keystroke being handled may feed the metrics: false in the
	-- focus guard's window mode, where only text automation is admitted.
	local _metrics_admitted = false
	local user_hotstring_native

	-- The expansion that just fired, kept only until the next keystroke. A
	-- Backspace pressed immediately after an expansion means "that is not what I
	-- wanted": the trigger comes back instead of the user having to delete the
	-- replacement by hand and retype it. Cleared by anything else, because an
	-- undo two words later would resurrect text from nowhere.
	local _undoable = nil
	-- Whether the previous character keystroke carried Shift, Alt or AltGr.
	local _previous_key_complex = false

	-- The suggestion currently on offer, so the same one is counted once rather
	-- than once per keystroke while it stays on screen. Declared here for the
	-- same reason as the line above: the closure that reads it is below.
	local _last_offered = nil

	-- 8.3b) Tap-holds and the navigation layer, run by this process in the
	-- keyboard hook. Required here rather than at file scope because main() is at
	-- LuaJIT's 60-upvalue limit. Declared before the pause controller below,
	-- whose closure reads it.
	-- tap_hold.toml is versioned like config.toml: migrated before the engine reads it.
	require("tap_hold.engine.writer").migrate_file(
		require("settings.engine.paths").config(require("tap_hold.engine.writer").FILE_NAME))
	local TapHold = require("tap_hold.engine.manager")
	-- Every feature the menu marks `requires = ["remap_runtime"]` grays while the
	-- capture cannot remap (tap_hold/ui/remap_capability.lua).
	require("tap_hold.ui.remap_capability").register(keyboard_hook)
	-- When the buffer forgets the current word: after a pause and on a click.
	-- Required here for the same upvalue budget as TapHold.
	local WordReset = require("hotstrings.engine.word_reset")
	-- The erase-to-text pause only where Windows and macOS pace it: a terminal,
	-- or an application nobody could name (the focus is unknown).
	injector.set_erase_pacing(function()
		return _cached_app_id == nil or WordReset.is_terminal_app(_cached_app_id)
	end)
	-- Typed, paced or pasted, per application and per text (insertion_policy.lua).
	injector.set_insertion_rule(function()
		return require("hotstrings.engine.matcher.insertion_policy").shipped("linux").rule(_cached_app_id)
	end)
	-- A browser's address bar selects its inline completion after the caret;
	-- the focus worker counts it (offsets, never text) only when a replacement
	-- fires in a known browser, so no other application pays the read.
	injector.set_inline_completion(function()
		if not WordReset.is_browser_app(_cached_app_id) or not privacy_owners.watch then return 0 end
		return privacy_owners.watch.selection_length(require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms")) or 0
	end)
	-- The action catalogue, bound once. It shares a module with the touchpad
	-- reader, whose lifecycle is its own: a reader that fails and stops must not
	-- take the tap actions with it.
	local action_catalogue = gestures
	privacy_owners.tap_hold_called, privacy_owners.tap_hold_initialized = pcall(function() return TapHold.init({
		keyboard_hook = keyboard_hook,
		dry_run = opts.dry_run,
		copies_once = function() return WordReset.is_terminal_app(_cached_app_id) end,
		capture_copy_owner = function()
			local guard = privacy_owners.context
			if not guard or type(guard.capture_text_owner) ~= "function" then return nil end
			return guard.capture_text_owner()
		end,
		execute_action = function(action, binding)
			if not action_catalogue then error("the action catalogue (gestures module) is not loaded") end
			local accepted = action_catalogue.execute_action(action, binding)
			if accepted == false then return false end
			-- The command's keys (Ctrl+V for paste) go straight to the virtual
			-- keyboard and never reach the hook: hotstrings.tap_hold_resets_word
			-- decides here whether the next key starts a word. An arrow is the
			-- exception: the effect observer below already applied the arrow policy
			-- to it, whoever asked, and this option must not overrule it.
			local effect = WordReset.is_arrow_combo(action_catalogue.emit_combo_for(action))
				and "arrow" or WordReset.apply_tap_action(engine, binding)
			if effect == "word_start" then _undoable = nil end
			Logger.debug(LOG, "Tap action '%s' — hotstring word %s.", tostring(action), effect)
			return accepted
		end,
		-- Every action the catalogue runs here, not only the gesture picker's
		-- list: a tap set to one of the others must not read as unsupported.
		action_names = function()
			return action_catalogue and action_catalogue.get_executable_action_names() or {}
		end,
		-- A one-shot result the layout has no key for is typed by the injector,
		-- which the engine never sees: its buffer no longer describes the line.
		on_text_injected = function()
			_undoable = nil
			engine:reset(false, nil, nil, "gone")
		end,
		defaults_path = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"),
		user_path = require("settings.engine.paths").config(require("tap_hold.engine.writer").FILE_NAME),
		-- The switch and the timings are config.toml rows on every OS.
		config_path = require("settings.engine.paths").config("config.toml"),
	})
	end)
	if not privacy_owners.tap_hold_called or privacy_owners.tap_hold_initialized ~= true then
		if not privacy_owners.tap_hold_called then
			Logger.error(LOG, "Tap-hold initialization failed: %s.", tostring(privacy_owners.tap_hold_initialized))
		end
		shutdown.request("tap-hold startup refused", "tap-hold startup refused")
		if shutdown.is_pending() then
			event_loop.run({ onIdle = shutdown.poll, onPeriodic = shutdown.poll, periodSec = 0.25 })
		end
		if shutdown.is_pending() then error("Tap-hold startup cleanup remains unacknowledged", 0) end
		error("Tap-hold initialization refused; refusing input capture", 0)
	end
	-- The keys the action catalogue emits never reach the hook, so their logical
	-- effect is published here once the virtual keyboard acknowledged them, for
	-- every origin (gesture, keyboard shortcut, tap-hold): an arrow follows
	-- hotstrings.arrow_resets_word and the AI navigation preference, and an
	-- Enter or Tab ends CapsWord when it is a checked delimiter.
	if action_catalogue then
		require("gestures.engine.terminal_chords").watch(function() return _cached_app_id end, WordReset.is_terminal_app)
		action_catalogue.set_effect_observer(function(_, combo)
			if WordReset.apply_emitted_combo(engine, combo) == "word_start" then _undoable = nil end
			local delimiter = WordReset.delimiter_key(combo)
			if delimiter and shortcuts and shortcuts.is_enabled() and shortcuts.is_caps_word_active() then
				shortcuts.caps_word_observe_control(delimiter)
			end
		end)
	end
	require("tap_hold.engine.writer_start")(TapHold)

	-- The desktop layout a pause, a resume and a quit switch to (Layout menu).
	do
		local InputSourceSwitch = require("layouts.adapters.input_source_switch")
		require("layouts.engine.emulation.pause_layout_switch").init({
			switcher = InputSourceSwitch.new(InputSourceSwitch.native_port()),
			preferences = require("layouts.engine.emulation.pause_layout_preferences"),
		})
	end

	local script_actions = ScriptActions.new({
		-- Runs when the script pauses: the user keeps typing text this engine
		-- never sees, so the resumed caret is not known to start a word (macOS
		-- discard_paused_text_context makes the same claim).
		reset = function()
			keystats.cancel_hold_intervals()
			_undoable = nil
			_last_offered = nil
			engine:reset(false)
		end,
		reload = perform_reload,
		-- A shortcut or gesture Quit is the same user Quit as the tray row: it
		-- cancels a reload in flight, waits for writes and tells a waiting update
		-- watcher, so the update is not rolled back (LCY-003).
		quit = function(reason) return privacy_owners.user_quit(reason) end,
		hide_preview = function() if tooltip_preview then tooltip_preview.hide() end end,
		hide_prediction = function() if llm_overlay then llm_overlay.hide() end end,
		cancel_prediction = prediction_engine and type(prediction_engine.cancel) == "function"
			and function() prediction_engine.cancel() end or nil,
		-- A pause and a resume are announced, as on macOS (shared keys and levels).
		notify = notifier and function(key, level)
			return notifier.send(require("core.i18n.engine.i18n").get(key), { level = level })
		end or nil,
		-- The tray grays every feature row while paused and its title row
		-- resumes; without a rebuild here the menu kept showing the old state.
		on_pause_change = function(paused)
			-- A pause or resume by hand ends a running timed pause's claim on it.
			require("shortcuts.engine.timed_pause_owner").changed(paused == true)
			if privacy_owners.end_wrap_selection then privacy_owners.end_wrap_selection() end
			if paused then keystats.cancel_hold_intervals() end
			keystats.discard_roi()
			-- A pause stops every metric, as on macOS and Windows; the focused
			-- application's time starts again with the resume.
			keystats.set_script_paused(paused == true)
			if not paused and _cached_app_id then keystats.on_app_focus(_cached_app_id) end
			if paused and gestures then gestures.release_clicks() end
			-- A paused script ends CapsWord, as on Windows: its CapsLock unlocks.
			if paused and shortcuts then shortcuts.cancel_caps_word("script paused") end
			-- A dead key pending in the emulation must not compose after the resume.
			if paused then require("layouts.engine.registry.emulation").drop_pending_dead_key() end
			-- The spotlight ring is an overlay of its own timer: a pause ends it.
			if paused then require("gestures.engine.pointer_spotlight").dismiss() end
			if gestures then gestures.set_program_paused(paused); gestures.set_window_switch_paused(paused) end
			if user_hotstring_native then user_hotstring_native.observe_input() end
			if dyn_hotstrings then dyn_hotstrings.invalidate_user_code("script pause transition") end
			-- A paused script remaps nothing: CapsLock is CapsLock again, and a
			-- modifier held through the pause is released.
			local remapper_paused = TapHold.set_paused(paused)
			-- A pause turns the AI's live mode off; resuming leaves it off.
			if prediction_engine then prediction_engine.on_pause_change(paused) end
			-- The local server discovery stops its network work and keeps its
			-- verdicts: the AI menu still configures the servers (EDD-1).
			local servers = package.loaded["ai.engine.local_servers.local_servers"]
			if paused and servers and servers.pause() ~= true then
				Logger.warn("pause", "Local API discovery still owns native cleanup debt.")
			elseif not paused and servers then
				servers.resume()
			end
			if rebuild_tray_menu then rebuild_tray_menu() end
			require("layouts.engine.emulation.pause_layout_switch").on_pause_change(paused)
			-- A paused driver looks at no game's chat.
			require("layouts.engine.game_keys_focus").on_pause_change(paused)
			return remapper_paused == true
		end,
	})
	-- Every Reload trigger restarts with this live pause (perform_reload).
	privacy_owners.script_actions = script_actions
	-- « pause 15 » in the hotstring palette ends its pause through this owner.
	require("shortcuts.engine.timed_pause_owner").install(script_actions)

	require("core.lifecycle.engine.reload.restart_pause").restore(script_actions,
		require("shortcuts.engine.script_chords").carry_pause_text)
	-- The layout of the live pause state, as macOS applies once its boot settles.
	require("layouts.engine.emulation.pause_layout_switch").start_safely(script_actions.is_paused())

	-- A control can change while app ID and window title stay identical. Raw Tab
	-- and pointer events therefore invalidate the AT-SPI verdict synchronously;
	-- the periodic loop probes only after the desktop has consumed the event.
	-- Says why text automation is open or withheld: log, diagnostics page, tray row.
	local TextAutomationStatus = require("platform.focus.text_automation_status")
	privacy_owners.watch = require("clipboard.adapters.field_report").attach(require("platform.focus.atspi_focus_watch").new({
		on_session_left = require("platform.input.home_row_stage").on_session_left(function()
			engine.forget_typed_word()
			require("clipboard.engine.history_owner").session_left()
		end) }))
	local secure_focus_guard = FocusGuard.new({
		watch      = privacy_owners.watch,
		detector   = secure_field_detector,
		keystats  = keystats,
		prediction = prediction_engine,
		now_ms     = Monotonic.now_ms,
		settle_ms  = Timings.ms("privacy", "focus_settle_ms"),
		retry_ms   = Timings.ms("privacy", "context_retry_ms"),
		capture_context_async = function(field, options, callback)
			if not window_info or type(window_info.start_privacy_context) ~= "function" then return nil end
			return window_info.start_privacy_context(field, options, callback)
		end,
		publish_context = function(context)
			_cached_app_id = context.app_id
			keystats.set_private_window(keystats.is_private_window(context.title))
			local password_app = keystats.is_unrecorded_app(context.app_id)
			if password_app then keystats.suppress() else keystats.unsuppress() end
			return true, keystats.is_context_protected(context.app_id, context.title)
		end,
		reset_text = function()
			keystats.discard_roi()
			_undoable = nil
			_last_offered = nil
			if tooltip_preview then tooltip_preview.hide() end
			if llm_overlay then llm_overlay.hide() end
			engine:reset(false, nil, nil, "elsewhere")
		end,
		-- Without a field verdict, the password-app list and the private-window
		-- filter still judge the window the compositor names; a session that
		-- names none admits text automation, metrics staying closed (TODO.md,
		-- decided 2026-11-25).
		window_policy = function()
			local app = _polled_window.app
			if app == nil then return true end
			if keystats.is_context_protected(app, _polled_window.title or "") ~= false then
				return false, "protected_context"
			end
			return true
		end,
		on_state = function(mode, reason) TextAutomationStatus.publish(mode, reason) end,
	})
	privacy_owners.context = secure_focus_guard
	TextAutomationStatus.bind(secure_focus_guard.automation_state, privacy_owners.watch.accessibility)
	-- A lasting condition gets its red tray row (component_status) at once.
	TextAutomationStatus.set_notice_listener(function() if rebuild_tray_menu then rebuild_tray_menu() end end)
	-- Attribute time only after the native field and its application/title have
	-- been joined. Until then the previous context is retired and no new interval
	-- may start, including when the asynchronous probe settles after startup.
	local function publish_admitted_focus()
		if secure_focus_guard.blocks_text() then keystats.discard_roi(); return false end
		local context = secure_focus_guard.current_context()
		if type(context) ~= "table" or type(context.app_id) ~= "string" or context.app_id == ""
			or keystats.is_unrecorded_app(context.app_id) then return false end
		local now = math.floor(Monotonic.now_ms())
		keystats.set_window_title(context.app_id, context.title, now)
		keystats.on_app_focus(context.app_id, now)
		keystats.observe_roi_context(context)
		return true
	end
	local function refresh_admitted_focus(immediate)
		local admitted = secure_focus_guard.refresh(immediate)
		if admitted then publish_admitted_focus() end
		return admitted
	end
	-- Close the input path before the hook starts, then publish a conclusive
	-- initial answer if the accessibility service is already usable.
	-- The worker only starts here: it loads while the tray and the services do,
	-- and its first answer is read below, before anything polls the focus.
	local focus_watch_started = privacy_owners.watch.start()
	local physical_privacy_admission = nil
	if input_capture_gate ~= nil then error("input capture gate already initialized") end
	input_capture_gate = InputCaptureGate.new({
		on_block = function()
			if privacy_owners.end_wrap_selection then privacy_owners.end_wrap_selection() end
			keystats.cancel_hold_intervals()
			_undoable = nil
			_last_offered = nil
			engine:reset(false)
			secure_focus_guard.invalidate()
			if tooltip_preview then tooltip_preview.hide() end
			if llm_overlay then llm_overlay.hide() end
			if prediction_engine and type(prediction_engine.cancel) == "function" then
				prediction_engine.cancel()
			end
		end,
	})
	local on_char
	if dyn_hotstrings then
		local native = UserHotstringRuntime.new({
			engine = engine, injector = injector, magic = MagicKey,
			detector = secure_field_detector, focus_guard = secure_focus_guard,
			capture_gate = input_capture_gate, dynamic = dyn_hotstrings,
			window_info = window_info, keystats = keystats,
			paused = script_actions.is_paused,
			replay_input = function(queued_input)
				for _, queued in ipairs(queued_input) do
					local ch = type(queued) == "table" and queued.char or queued
					local scancode = type(queued) == "table" and queued.scancode or nil
					if not pcall(on_char, ch, scancode) then
						Logger.error(LOG, "Programmable output committed but queued input replay failed.")
						return false
					end
				end
				return true
			end,
		})
		user_hotstring_native = native
		if dyn_hotstrings.start_user_code(native) ~= true then
			error("programmable hotstring native generation did not initialize")
		end
		local user_preferences = require("hotstrings.engine.matcher.preferences")
		if dyn_hotstrings.set_user_code_time_activation(
			user_preferences.get(require("settings.engine.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS)) ~= true then
			error("canonical programmable-hotstring interval did not commit before hook startup")
		end
		if dyn_hotstrings.set_user_code_enabled(user_preferences.get(require("settings.engine.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED)) ~= true then
			Logger.error(LOG, "Programmable hotstrings remain closed after source admission refusal.")
		end
	end

	-- 8.5) Define the character callback.
	local function handle_char(ch, scancode)
		if user_hotstring_native then user_hotstring_native.observe_input() end
		-- Any other key than the Tab that takes it lets the result of a sum go.
		require("hotstrings.engine.expander.typed_sum").withdraw()
		-- If an injection is in flight, queue this character so it is replayed
		-- after the synthetic backspace+replacement events complete. This
		-- prevents physical keystrokes from interleaving with injected text
		-- and corrupting the output (the "abcd"→"acd" class of race bug).
		if injector._is_injecting() then
			injector._queue_char({ char = ch, scancode = scancode })
			require("metrics.engine.typed_input_withheld").record("queued_during_injection")
			return
		end
		if script_actions.is_paused() then return end
		-- A game in game mode types plain QWERTY: no Ergopti layer reads its keys
		-- (layouts/engine/game_keys_focus.lua, the shared game_chat.lua).
		if require("layouts.engine.game_keys_focus").gaming(scancode) then return end

		-- A checked CapsWord delimiter ends CapsWord before anything else reads
		-- the character, the bare Tab included (it returns just below).
		if shortcuts and shortcuts.is_enabled() and shortcuts.is_caps_word_active() then
			shortcuts.caps_word_observe_text(ch)
		end

		-- The raw Tab has already been passed through to the desktop. Its target
		-- control is not necessarily focused yet, so invalidate now and wait for
		-- the off-input-path settle/probe cycle. Nothing from the new control may
		-- reach a hotstring, metric buffer, log, or model in that interval.
		if ch == "\t" then
			local admission = physical_privacy_admission
			physical_privacy_admission = nil
			if not (admission and admission.code == scancode and not admission.allowed)
				and not secure_focus_guard.blocks_text() then
				keystats.record_roi_text(ch, secure_focus_guard.current_context(),
					function(word) return engine:is_known_trigger(word) end)
			end
			secure_focus_guard.invalidate()
			return
		end
		local admission = physical_privacy_admission
		physical_privacy_admission = nil
		-- Counted, never the character: these returns once lost typing silently.
		if admission and admission.code == scancode then
			if not admission.allowed then
				keystats.discard_roi()
				require("metrics.engine.typed_input_withheld").record("press_not_admitted")
				return
			end
			_metrics_admitted = admission.metrics == true
		else
			local allowed, mode = secure_focus_guard.text_automation()
			if not allowed then
				keystats.discard_roi()
				require("metrics.engine.typed_input_withheld").record("field_not_admitted")
				return
			end
			_metrics_admitted = mode == "field"
		end
		-- The window mode admits the expansion, never the metrics of its text.
		if not _metrics_admitted then keystats.discard_roi() end

		-- Retain this field before preview, metrics or prediction callbacks yield,
		-- from the receipt this key's admission proved: a key never waits.
		local destination = secure_focus_guard.capture_text_owner(nil, true)

		-- The preview describes the buffer as it was; the character being typed
		-- now changes it. It is not hidden here: the request below replaces or
		-- hides it once the engine has re-evaluated, so a word being typed keeps
		-- one bubble instead of hiding and drawing it again on every character.
		-- A row on offer before this key keeps the dictionary layer silent on it.
		local preview_was_showing = tooltip_preview ~= nil and tooltip_preview.is_offered() == true

		-- Any keystroke that is not the immediate Backspace ends the undo window.
		-- Kept this narrow deliberately: an undo that survived a word of typing
		-- would insert a trigger in a place the user had moved on from.
		-- This character also decides the driver's own space before it, if any.
		local after_magic_space = _undoable and _undoable.magic_key_space
		_undoable = nil

		-- Monotonic wall clock: the keystats derives real inter-keystroke delays
		-- from this. The CPU clock barely advances between keystrokes on Linux, so
		-- it would make every recorded delay meaningless.
		local now_ms = math.floor(Monotonic.now_ms())

		-- A Shift, Alt or AltGr keystroke is slower than a bare letter: the expansion
		-- delay widens for it (hotstrings/engine/expansion_delay.lua, the shared
		-- rule). The previous character keystroke is the delay's reference key.
		local held_now = keyboard_hook.held_modifiers()
		local key_is_complex = (held_now.shift or held_now.alt or held_now.altgr) and true or false
		local previous_key_was_complex = _previous_key_complex
		_previous_key_complex = key_is_complex

		-- A pause longer than hotstrings.idle_reset_seconds ends the word: the
		-- buffered text was typed before it and this key starts a new one, so a
		-- word-start hotstring fires again instead of reading stale context. An
		-- empty buffer at a word start has nothing to forget and keeps the empty
		-- line a terminal Enter left (reset_after_pause).
		if WordReset.observe_key(now_ms) then
			_last_offered = nil
			local text_before_pause = engine:current_buffer()
			if engine:reset_after_pause() then
				require("hotstrings.engine.dynamic.typography.layer").hold(text_before_pause)
				Logger.debug(LOG, "Idle pause — the next key starts a new word.")
			end
		end

		-- Detect current app for per-app keystats stats. Read from the
		-- process_lifecycle focus cache (updated off the input path at 250 ms
		-- intervals) so no subprocess is spawned on the keystroke thread. The
		-- cache variable is an upvalue declared before on_char (getFocused()
		-- used to be called here, forking up to 5 subprocesses per keystroke).
		local app_id = _cached_app_id or "Unknown"

		-- Check password suppression.
		local unrecorded = keystats.is_unrecorded_app(app_id)
		if unrecorded then keystats.suppress() else keystats.unsuppress() end
		-- A field nobody could classify may be a password: its text is no last word.
		if unrecorded or not _metrics_admitted then engine:withhold_typed_word() end

		if _metrics_admitted then
			keystats.on_keydown(ch, now_ms, app_id, scancode)
			keystats.record_roi_text(ch, secure_focus_guard.current_context(),
				function(word) return engine:is_known_trigger(word) end)
		end

		-- `is_terminator` opens the engine's end-char path, where a trigger that
		-- did NOT opt into auto_expand is allowed to fire. Without it every entry
		-- behaved as auto and "ya" expanded in the middle of "yaourt".
		-- `terminator_consumed` stays separate: every end-char must be erased to
		-- reach the trigger, but only catalogue entries with consume=true stay
		-- erased. The others are replayed after the replacement.
		local is_terminator = terminators_mod.is_terminator(ch)

		-- The per-category expansion delay of one match, or of one further step of
		-- a cascade (the first step's gap is the typed pause, a later step's gap is
		-- measured over the produced text). Nothing consumed it until 2026-08-05:
		-- hotstrings_config.resolve() had no production caller at all, so the whole
		-- five-rung cascade, the shared DelayResolver and every override the
		-- settings window persisted resolved into nothing, and setting a delay
		-- saved it to disk and changed no behavior.
		--
		-- The semantics are macOS's and Windows's: the delay is the time between the
		-- LAST LETTER OF THE INPUT and the EXPANDER (the magic key when the trigger
		-- ends with it, otherwise the end character), and 0 means "always". The engine
		-- keeps timestamps aligned with its rolling buffer, including resets and
		-- chained expansions, and reports that one interval.
		-- The clock's resolution goes with the stamps: without luv it counts whole
		-- seconds, and a trigger typed across a second boundary read as a pause.
		local function within_delay(result)
			if not (hotstrings_config and type(hotstrings_config.resolve) == "function") then return true end
			local ok_delay, resolved = pcall(hotstrings_config.resolve, result.group, result.section)
			local delay_sec = ok_delay and type(resolved) == "table" and tonumber(resolved.delay) or nil
			if not delay_sec or delay_sec ~= delay_sec or delay_sec == math.huge or delay_sec < 0 then
				Logger.error(LOG, "Expansion delay could not be resolved — the match was refused.")
				return false
			end
			if not ExpansionDelay.allows(result, delay_sec, Monotonic.resolution_ms(),
				key_is_complex, previous_key_was_complex, result.group) then
				Logger.debug(LOG,
					"Expired: trigger of %d byte(s) waited %.2fs for its expander, its category allows %.2fs.",
					#(result.trigger or ""),
					(tonumber(result.expander_gap_ms) or math.huge) / 1000, delay_sec)
				return false
			end
			return true
		end

		local result = engine:on_char(ch, {
			is_terminator       = is_terminator,
			terminator_consumed = is_terminator
				and terminators_mod.terminator_is_consumed(ch),
			typed_at_ms         = now_ms,
			cascade_max_arrows  = WordReset.cascade_max_arrows(),
			cascade_gate        = within_delay,
		})

		if result and not within_delay(result) then result = nil end
		-- hotstrings.disabled_apps: the matcher keeps the word (the dictionary
		-- and the AI read it) but nothing expands, the repeat and the dynamic
		-- rules included.
		local hotstrings_on = require("layouts.engine.game_keys_focus").hotstrings_on(scancode,
			require("hotstrings.engine.catalogue.language_settings").disabled_apps(), _cached_app_id)
		if not hotstrings_on then result = nil end
		-- A hotstring that waits for the next key keeps every lower layer out.
		local waiting = engine:is_waiting()
		-- The space that follows a hotstring the magic key expanded, never in a field
		-- nobody could read; typed next, a sign of the word takes it back.
		if result then
			require("hotstrings.engine.expander.magic_key_space").extend(result, ch, _cached_app_id,
				_metrics_admitted and not secure_focus_guard.blocks_text())
		elseif after_magic_space and not waiting then
			result = require("hotstrings.engine.expander.magic_key_space").typed(ch, engine, _cached_app_id)
		end

		-- The magic-key repeat, when nothing else matched: `po★` gives `poo`. A real
		-- match always wins, which is why this is tested against `result` being nil
		-- rather than run before the engine.
		-- A dynamic rule the magic key completes (« dt★ », « @p★ ») is a match the
		-- dynamic engine owns below: the repeat, never the user's own, must not claim it.
		if not (result or waiting) and hotstrings_on and RepeatKey.is_enabled()
			and not require("hotstrings.engine.catalogue.language_settings").personal_only() and not (dyn_hotstrings and dyn_hotstrings.is_enabled()
			and dyn_hotstrings.claims(engine:current_buffer(), engine:buffer_starts_at_word_boundary())) then
			local repeated = RepeatKey.resolve(engine:current_buffer(), MagicKey.get(), engine:buffer_starts_at_word_boundary())
			-- The repeat answers the magic key within its category's window, the
			-- complex-key widening included, as on macOS (decision of 2026-11-06):
			-- a magic key typed long after the letter is no repeat; 0 is always.
			if repeated and not within_delay(
				{ trigger = MagicKey.get(), expander_gap_ms = (engine:tail_timing_receipt(2) or {}).expander_gap_ms,
					group = RepeatKey.WINDOW_CATEGORY }) then
				repeated = nil
			end
			if repeated then
				result = {
					trigger         = MagicKey.get(),
					typed_trigger   = MagicKey.get(),
					replacement     = repeated.replacement,
					backspace_count = repeated.backspace_count,
					group           = require("settings.engine.keys").COMMAND.REPEAT_KEY,
					-- The repeated word stays in the matcher (a second repeat, a
					-- shipped correction), as on Windows and macOS.
					final_result    = false,
					-- A character repeated out of a private expansion is derived from it.
					is_private      = engine:derives_from_private(repeated.backspace_count),
				}
			end
		end

		-- hotstrings.reminder_mode in a field whose verdict is known, then the result of a sum « = » ends (typed_sums), never in a field that may hold a password.
		if not (result or waiting) and hotstrings_on then
			result = (_metrics_admitted and require("hotstrings.engine.expander.reminder").on_char(ch, _cached_app_id)) or require("hotstrings.engine.expander.typed_sum").result(ch, engine, _metrics_admitted and not secure_focus_guard.blocks_text())
		end

		-- The dictionary layer when nothing else matched: the word this end
		-- character finished is corrected as an autocorrection hotstring (same
		-- burst, Backspace undo and ledger below). A dynamic rule claiming the
		-- buffer and a preview row on offer both outrank it
		-- (dictionary/engine/dictionary_layer.lua).
		if not (result or waiting) and is_terminator and require("dictionary.engine.dictionary_layer").is_ready()
			and not (dyn_hotstrings and dyn_hotstrings.is_enabled()
			and dyn_hotstrings.claims(engine:current_buffer(), engine:buffer_starts_at_word_boundary())) then
			result = require("dictionary.engine.dictionary_layer").correction({
				buffer = engine:current_buffer(), at_boundary = engine:buffer_starts_at_word_boundary(),
				terminator = ch, app_id = _cached_app_id, is_terminator = terminators_mod.is_terminator,
				preview_showing = preview_was_showing, blocked = secure_focus_guard.blocks_text(),
				learnable = _metrics_admitted,
			})
		end

		-- Typography comes last of all: apostrophes, quotes, spaces, ellipsis and
		-- dashes (design page typography.md), never in a field nobody could read.
		if not (result or waiting) and hotstrings_on then
			result = require("hotstrings.engine.dynamic.typography.typography_result").of(ch, engine, _cached_app_id,
				_metrics_admitted and not secure_focus_guard.blocks_text())
		end

		-- Ordinary and single-field dynamic expansions share the admitted field.
		-- Tabs between explicitly configured fields keep their separate protocol.
		if result and not destination then result = nil end
		-- A bare Enter in a terminal submitted the line: the next prompt is
		-- empty, and a Backspace there deletes nothing (word_reset rule 7).
		if not result then WordReset.apply_typed_newline(engine, ch, app_id) end
		local queued_input, expansion_committed = nil, false
		if result then
			-- A private mapping's trigger is a fragment of its own secret — the
			-- first six characters of the IBAN, the first five digits of the SSN —
			-- so neither half of this line may be printed. The driver's default
			-- level is DEBUG and this log is kept for 14 days, which makes it the
			-- same sink as the database as far as a leak is concerned.
			--
			-- An ordinary trigger is still text the user typed, and its replacement
			-- is often their own prose, so no fire prints either: only lengths, which
			-- is all a timing or erase-count bug needs. Debug, not info, because this
			-- runs on the keystroke that fired.
			Logger.debug(LOG, "Match fired (%s, trigger %d char(s), replacement %d char(s), bc=%d).",
				result.is_private and "private" or "ordinary",
				utf8.len(result.trigger or "") or #(result.trigger or ""),
				utf8.len(result.replacement or "") or #(result.replacement or ""),
				result.backspace_count)
			expansion_committed = opts.dry_run
			if result.template and not opts.dry_run then
				-- A template renders and executes through its own runner: its
				-- providers, the secure-field gate and the operation transaction.
				-- A refusal types nothing and leaves the trigger as it is.
				injector._begin_injection()
				-- A text chosen in a window lands later: the line is then unknown.
				local ok_run, outcome = pcall(require("hotstrings.engine.template.runner").fire, result, destination,
					{ palette = function() return require("hotstrings.ui.hotstring_palette") end,
						place = function(size) return require("core.ui.ui.tooltip.placement").at_caret(size) end,
						landed = function() _undoable = nil; engine:reset(false, nil, nil, "gone") end })
				queued_input = injector._end_injection()
				expansion_committed = ok_run and outcome.ok == true
				if not ok_run then
					Logger.error(LOG, "A template expansion raised: %s.", tostring(outcome))
				end
				if not expansion_committed then _undoable = nil end
				if not expansion_committed and not (ok_run and outcome.refused) then engine:reset(false, nil, nil, "gone") end
			elseif not opts.dry_run then
				injector._begin_injection()
				local replay_terminator = result.replay_terminator
				-- An output that presses keys goes through its parsed tokens, and only
				-- its typed text reaches the telemetry below.
				local parsed_output = result.has_key_tokens
					and require("hotstrings.engine.output_tokens").parse(result.replacement) or nil
				local ok_delivery, delivery = pcall(
					parsed_output and injector.inject_tokens or injector.inject,
					result.backspace_count,
					parsed_output and parsed_output.tokens or result.replacement,
					result.is_private,
					replay_terminator,
					destination
				)
				queued_input = injector._end_injection()
				expansion_committed = ok_delivery and type(delivery) == "table"
					and delivery.ok == true
				local delivery_error = ok_delivery and type(delivery) == "table"
					and delivery.error or delivery

				if expansion_committed then
					-- The tray's « Ne plus jamais corriger « … » » acts on this one.
					require("hotstrings.engine.catalogue.language_settings").note_fired(result)
					-- Logical telemetry and undo are commit records: publishing either
					-- before the last checked SYN_REPORT invents an expansion the target
					-- application may never have received.
					if _metrics_admitted and not result.erased and not result.unrecorded then
						keystats.record_hotstring(app_id, result.trigger,
							parsed_output and parsed_output.text or result.replacement,
							now_ms, result.group, result.backspace_count, result.is_private, replay_terminator)
					end
					-- An output that pressed a key moved the caret: no Backspace undoes it.
					_undoable = require("hotstrings.engine.expander.undo_record").of(result, {
						restores = not parsed_output and WordReset.backspace_restore_enabled(),
						buffer = engine:current_buffer(), boundary = engine:buffer_starts_at_word_boundary(),
						destination = destination, committed_ms = Monotonic.now_ms(),
					})
				else
					-- An uncommitted output leaves the line in an unknown state: the
					-- next key must not borrow a word start it cannot prove.
					_undoable = nil
					engine:reset(false, nil, nil, "gone")
					local report = ok_delivery and type(delivery) == "table" and delivery.cleanup_ok == true
						and delivery_error == require("diagnostics.engine.adapter_errors").PROGRAMMABLE_PUBLICATION_STALE and Logger.warn or Logger.error
					report(LOG, "Expansion output did not commit — logical state invalidated: %s.",
						tostring(delivery_error))
				end
			end
			-- final_result means "this expansion is the end of it": drop the
			-- buffer so nothing can chain off the replacement. Otherwise keep the
			-- expanded text in the buffer, which is what Windows and macOS do —
			-- resetting unconditionally is why Linux could never chain, and made
			-- final_result unobservable here.
			-- An action entry also drops the undo: its action changes the context.
			if expansion_committed and CommitFollowup.apply(engine, result) then
				_undoable = nil
			end
		end

		-- The preview bubble (core/ui/ui/tooltip/preview.lua gates it on its toggles).
		-- When an expansion just fired, only a longer hotstring that can still take
		-- its text back is offered: the bubble describes what is ABOUT to happen.
		if tooltip_preview then
			local ok_preview, err_preview = pcall(function()
				-- Nothing is offered where nothing fires (hotstrings.disabled_apps).
				local candidates, over = {}, 0
				if hotstrings_on then candidates, over = engine:candidates(PREVIEW_MAX_CANDIDATES, MagicKey.get()) end
				if result then for index = #candidates, over + 1, -1 do candidates[index] = nil end end
				-- The @-family's SECOND candidate source. `engine:candidates()` reads
				-- the static matcher's buckets, and no @-tag has ever been in them:
				-- the single-letter tags live in the dynamic engine and the
				-- multi-letter combos are resolved at fire time and registered
				-- nowhere. So the whole family expanded correctly and previewed
				-- nothing — the identical gap Windows had, closed the identical way.
				--
				-- Prepended, not appended: this row is the one the magic key will
				-- actually deliver (the static matcher has nothing for "@…"), and the
				-- bubble renders the first row undimmed.
				if hotstrings_on and not result and dyn_hotstrings and type(dyn_hotstrings.preview_candidates) == "function" then
					local extra = dyn_hotstrings.preview_candidates(engine:current_buffer(),
						engine:buffer_starts_at_word_boundary())
					for index = #extra, 1, -1 do
						table.insert(candidates, 1, extra[index])
					end
				end
				if #candidates == 0 then
					tooltip_preview.hide()
					-- Nothing is on offer any more, so the next distinct offer counts
					-- again even if it repeats the one before.
					_last_offered = nil
					return
				end
				-- "star" while the last character typed is the magic key, since that
				-- is the family about to validate; "autocorrect" otherwise. The kind
				-- decides which of the four toggles gates the bubble.
				local magic_next = over > 0 and candidates[1].by_magic
				local kind = (magic_next or over == 0 and ch == MagicKey.get()) and "star" or "autocorrect"
				-- Drawn once the throttle window closes, off this keystroke. Only a
				-- drawn offer is counted: one refused (a toggle, the category or the
				-- renderer) or replaced by the next key before its draw was never
				-- seen, so it neither counts nor deduplicates the next, visible one.
				local metrics_admitted = _metrics_admitted
				tooltip_preview.request(candidates, kind, function(drawn)
					-- Counted once per DISTINCT offer, not once per keystroke. The bubble
					-- redraws while the same candidate stays on top, and counting each
					-- redraw would inflate the denominator without bound — the
					-- acceptance rate would fall towards zero the longer the user
					-- hesitated, which is backwards.
					local top = drawn[1]
					local offered = type(top) == "table" and (top.trigger or top.key or top.label) or tostring(top)
					if offered and offered ~= _last_offered then
						_last_offered = offered
						if metrics_admitted then keystats.record_suggestion(app_id, "hotstring", now_ms) end
					end
				end)
			end)
			if not ok_preview then
				Logger.error(LOG, "Preview failed: %s", tostring(err_preview))
			end
		end

		-- Feed the character AND the current typing buffer to the LLM prediction
		-- engine. Without the buffer arg, prediction_engine.on_char early-returns
		-- (it needs the buffer to detect its trigger sequences) so the LLM never
		-- predicted anything.
		-- Materialize the buffer ONCE per keystroke and pass the same string to
		-- both consumers — table.concat over up to 256 codepoints is O(buffer)
		-- heap allocation, and the buffer does not change between the two calls.
		if prediction_engine or (dyn_hotstrings and dyn_hotstrings.is_enabled()) then
			local buf = engine:current_buffer()
			local start_is_boundary = engine:buffer_starts_at_word_boundary()
			-- The window mode admits the expansion, never the AI (INVARIANTS 6):
			-- fed there, the prediction kept the unjoined field's empty target
			-- for the whole word and refused every later request on it.
			if prediction_engine and _metrics_admitted then
				local predicted, prediction_err = pcall(function()
					-- The AI completes its own typing context, not the word buffer.
					prediction_engine.on_char(ch, engine:ai_context():text(), {
						app_id = app_id,
						-- The field this key's admission proved, without another barrier.
						focus = secure_focus_guard.admitted_text_identity(),
						-- The preview's own rows: the window also shows AI suggestions.
						hotstring_preview_visible = tooltip_preview
							and tooltip_preview.is_offered() or false,
					})
				end)
				-- Its error type is recorded: a discarded raise left later triggers silent.
				if not predicted then
					require("metrics.engine.typed_input_withheld").record("prediction_refused", prediction_err)
				end
			end
			-- Dynamic hotstrings: check if the trigger character just fired an
			-- @-tag expansion (e.g. "@p★" → first name, "td★" → date).
			-- Must run AFTER the static hotstring matcher so explicit triggers
			-- take precedence over dynamic expansions.
			if not opts.dry_run and hotstrings_on and dyn_hotstrings and dyn_hotstrings.is_enabled() and not (result or waiting) then
				-- The built-in dates, @-tags and @-combos honor the expansion delay
				-- like every other source: the tail they would erase, the trigger
				-- included, is timed by this engine and judged by the same gate.
				local function dynamic_within_delay(group, section, count)
					local timing = engine:tail_timing_receipt(count)
					if not timing then return false end
					timing.group, timing.section, timing.trigger = group, section, "dynamic " .. tostring(section)
					return within_delay(timing)
				end
				local ok_dh2, expanded, dynamic_event = pcall(function()
					return dyn_hotstrings.on_trigger(buf, ch, start_is_boundary, destination, dynamic_within_delay,
						_metrics_admitted and not secure_focus_guard.blocks_text() and function(text)
							return require("hotstrings.engine.expander.magic_key_space").after(text, _cached_app_id)
						end or nil)
				end)
				if ok_dh2 and expanded then
					if dynamic_event and not dynamic_event.pending_user and _metrics_admitted then
						-- The seventh argument is not optional, whatever its default
						-- says. The STATIC path a hundred lines up has always passed
						-- `result.is_private`; this one never did, so every @-tag
						-- expansion — the single-letter ones included, which have
						-- existed since this driver shipped — wrote its resolved value
						-- into the keystats's per-character synthetic record in full.
						-- For "@i★" that is the user's IBAN, one entry per character,
						-- persisted and replicated. Windows redacts the equivalent
						-- record and macOS skips it; Linux was writing it.
						keystats.record_hotstring(app_id, dynamic_event.trigger,
							dynamic_event.replacement, now_ms, dynamic_event.h_type,
							dynamic_event.backspace_count, dynamic_event.is_private, dynamic_event.space)
					end
					if dynamic_event and dynamic_event.space then
						_undoable = require("hotstrings.engine.expander.magic_key_space").note(nil, destination)
					end
					-- Dynamic expansion consumed the trigger — reset the engine
					-- buffer so the expansion text doesn't trigger further matches.
					-- The AI context mirrors what the application received instead
					-- (forgotten when it is private or has no logical text).
					if not dynamic_event or not dynamic_event.pending_user then
						if dynamic_event and type(dynamic_event.replacement) == "string"
							and type(dynamic_event.backspace_count) == "number" then
							local deletes, is_private = dynamic_event.backspace_count, dynamic_event.is_private
							local text = dynamic_event.replacement .. (dynamic_event.space or "")
							engine:reset_after_text(deletes, text, is_private)
							engine:replaced(deletes, text, is_private)
						else
							engine:reset(nil, nil, "keep", "gone")
							engine:forget_ai_context()
						end
					end
				end
			end
		end

		-- The dictionary completion of the word being typed, once the hotstring
		-- preview and the AI had their turn: either on screen outranks it.
		if require("dictionary.engine.dictionary_layer").is_ready() then
			require("dictionary.engine.dictionary_layer").on_key({
				expanded = result ~= nil, is_terminator = is_terminator,
				buffer = engine:current_buffer(), at_boundary = engine:buffer_starts_at_word_boundary(),
				app_id = _cached_app_id, is_terminator_char = terminators_mod.is_terminator,
				preview_showing = tooltip_preview ~= nil and tooltip_preview.is_offered() == true,
				blocked = secure_focus_guard.blocks_text(),
			})
		end
		if not result and hotstrings_on then
			require("hotstrings.engine.expander.typed_sum").offer(ch, _metrics_admitted and not secure_focus_guard.blocks_text())
		end

		-- Finish the triggering character's prediction work before newer input.
		-- The matcher already reflects the committed expansion, so queued input
		-- can itself match or chain without reversing the AI's character order.
		-- A refused template typed nothing, but the keys typed while it read its
		-- sources still reach the matcher, in order.
		if expansion_committed or (result and result.template) then
			for _, queued in ipairs(queued_input or {}) do
				local queued_ch = type(queued) == "table" and queued.char or queued
				local queued_scancode = type(queued) == "table" and queued.scancode or nil
				local ok, err = pcall(on_char, queued_ch, queued_scancode)
				if not ok then Logger.error(LOG, "Error replaying a queued character: %s", tostring(err)) end
			end
		end

	end
	on_char = input_capture_gate.guard(handle_char)
	-- The character callback is the segment between the key event and the
	-- hotstring/injection work, so a slow keystroke is attributed to it rather
	-- than to the whole input.dispatch span that also contains the tap-hold path.
	do
		-- Required here, not at file level: main() sits at LuaJIT's 60-upvalue limit.
		local Perf = require("core.logger.engine.perf_counters")
		local guarded_char = on_char
		on_char = function(ch, scancode)
			_navigation.last = ch == "\t" or ch == "\n" or ch == "\r"
			local started = Perf.clock()
			-- A blocked gate answers (nil, reason); both values go back unchanged.
			local result, reason = guarded_char(ch, scancode)
			Perf.span("input.char", started)
			return result, reason
		end
	end

	-- All physical keydowns, including modifiers and navigation keys, feed the
	-- separate hardware heatmap. Character handling above records only printable
	-- output, so this callback is the single place that prevents special keys
	-- from disappearing and avoids a printable-key double count.
	local capture_owned_scancodes = {}
	local function handle_physical(scancode, _key_name, _char, value, source)
		if value ~= InputEvent.VALUE_DOWN then
			-- A modifier tapped alone ends the typing burst (TWD-2).
			if value == InputEvent.VALUE_UP and not script_actions.is_paused() then
				keystats.record_physical_release(scancode)
			end
			return
		end
		TapHold.observe_copy_activity()
		-- Any key press ends a gesture's click hold, as on Windows.
		if gestures then gestures.release_clicks_on_activity() end
		capture_owned_scancodes[scancode] = nil
		local allowed, mode = secure_focus_guard.text_automation()
		physical_privacy_admission = { code = scancode, allowed = allowed, metrics = mode == "field" }
		if not allowed then return end
		if user_hotstring_native then user_hotstring_native.observe_input() end
		-- The window mode admits the expansion, never the key's metrics.
		if mode ~= "field" then return end
		-- A paused driver feeds neither the heatmap nor the live WPM (EDD-1).
		if script_actions.is_paused() then return end
		local app_id = _cached_app_id or "Unknown"
		if keystats.is_unrecorded_app(app_id) then
			keystats.suppress()
		else
			keystats.unsuppress()
		end
		-- A media key counts under its semantic identity, with the device its
		-- owned descriptor reads, never on the numeric heatmap.
		if keystats.media_id(scancode) then
			keystats.record_media_press(app_id, scancode, keyboard_hook.source_device_identity(source))
			return
		end
		-- A Ctrl, Alt or Super chord ends the typing burst; AltGr types text (TWD-2).
		-- The key's own role comes from the live keymap: a fifth-level key on a
		-- Ctrl position types text, tapped alone too.
		local held = keyboard_hook.held_modifiers()
		local shortcut = (held.ctrl or held.alt or held.meta) and true or false
		keystats.record_physical_key(app_id, scancode, math.floor(Monotonic.now_ms()), shortcut,
			keyboard_hook.held_modifier_role(source, scancode))
	end
	local on_physical = input_capture_gate.guard(handle_physical,
		function(scancode, _key_name, _char, value)
			if value == InputEvent.VALUE_DOWN then capture_owned_scancodes[scancode] = true end
		end)
	do
		-- Game mode and chat mode follow every physical press and release, a
		-- capture's included: the chat opens whatever the gate admits.
		local guarded_physical = on_physical
		-- Every press, a capture's included, delays the tick's work in the
		-- configuration folder until the keyboard is quiet again.
		local InputActivity = require("core.events.input_activity")
		on_physical = function(scancode, key_name, char, value, source)
			if value ~= InputEvent.VALUE_UP then InputActivity.note_press() end
			if value == InputEvent.VALUE_DOWN then require("clipboard.adapters.owed_restore").before_press(scancode) end
			require("layouts.engine.game_keys_focus").on_physical(scancode, value)
			require("shortcuts.engine.sequences").on_physical(scancode, value)
			return guarded_physical(scancode, key_name, char, value, source)
		end
	end

	-- 8.6) Initialize the LLM prediction engine if available. The context
	-- length is read from its settings, which the menu writes.
	if prediction_engine then
		privacy_owners.selection = require("clipboard.adapters.selection_transaction").new({
			capture_text_owner = secure_focus_guard.capture_text_owner,
			focus_id = secure_focus_guard.focused_text_identity,
			-- Selection reads and writes share the daemon's exact field identity.
			privacy_guard = secure_focus_guard.blocks_text,
		})
		require("hotstrings.adapters.editor_selection").start(privacy_owners, secure_focus_guard)
		prediction_engine.init({
			engine        = engine,
			context       = engine:ai_context(),
			is_paused     = script_actions.is_paused,
			privacy_guard = secure_focus_guard.blocks_text,
			privacy_context = secure_focus_guard.current_context,
			hotstring_preview_showing = tooltip_preview and tooltip_preview.is_offered or nil,
			-- How a manual prediction request says why it was refused: the daemon's
			-- one transient surface outside the prediction overlay.
			notify        = function(text)
				if not notifier then return false end
				-- send() reports its own failures and returns nothing.
				notifier.send(text, { level = "info" })
				return true
			end,
			triggers      = { "//", ";;", "--" },
			overlay       = llm_overlay,
			apply_prediction = function(candidate, context, authorized)
				if opts.dry_run then return false, "dry_run" end
				if type(context) ~= "table" or type(context.focus) ~= "string" or context.focus == ""
					or type(authorized) ~= "function" or not authorized() then return false end
				local destination = secure_focus_guard.capture_text_owner(context.focus)
				if not destination or not authorized() then return false end
				-- The offer and the original field must both survive clipboard I/O.
				-- Per-key authorization remains RAM-only; neither guard borrows a successor.
				local publication = {
					current = function() return authorized() and destination.current() and authorized() end,
					cached = function() return authorized() and destination.cached() and authorized() end,
				}
				-- Generated text may contain the user's context; never put it in trace logs.
				local result = injector.inject(candidate.deletes, candidate.to_type, true, nil, publication)
				return type(result) == "table" and result.ok == true and publication.cached()
			end,
			-- Revalidate the original range before injection, then retain its exact
			-- field and originating action across blocking output phases.
			read_selection = function(focus, authorized, callback)
				if opts.dry_run then callback(false, "", "dry run"); return false end
				return privacy_owners.selection.read(focus, authorized, callback)
			end,
			cancel_selection = function() return privacy_owners.selection.cancel() end,
			replace_selection = function(text, receipt, authorized, callback)
				if opts.dry_run then callback(false); return false end
				local invalidated = false
				local function invalidate_document()
					if invalidated then return end
					invalidated = true
					_undoable = nil
					-- The caret sits after replaced text the engine never typed.
					engine:reset(false)
				end
				return privacy_owners.selection.replace_staged(receipt, text, authorized, function(value, publication)
					return injector.prepare_selected(value, publication)
				end, function(committed, physical)
					if committed or (type(physical) == "table" and physical.payload_written == true) then invalidate_document() end
					callback(committed)
				end, invalidate_document)
			end,
			-- Retain the exact active text control: programmatic field changes can
			-- happen inside one native window without any pointer or keyboard event.
			focus_id = secure_focus_guard.focused_text_identity,
			-- The AI agent's context: the application and the window title the
			-- user is in, read live like focus_id.
			focused_window = window_info and function()
				local info = window_info.getFocused()
				return { app = info.appId or "", title = info.windowTitle or "" }
			end or nil,
			-- llm_agent_command asks for the command in a native entry.
			ask_text = function(title, prompt, on_answer)
				if opts.dry_run then return false end
				return require("core.ui.ui.text_prompt").ask_async(title, prompt, "", false, nil, on_answer)
			end,
			-- The screen actions capture to a private file with the screenshot
			-- actions' tools; the engine reads and deletes it.
			capture_screen = function(mode, max_edge, on_done)
				if opts.dry_run then return nil, "dry run" end
				return require("platform.system.screen_capture").capture(mode, max_edge, on_done)
			end,
			-- The tray's live submenu checks the live prompt: redrawn when a
			-- binding turns live mode on or off.
			on_live_change = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			-- The tray's agent rows check the mode: redrawn when a binding switches it.
			on_agent_mode_change = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			on_models_changed = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
				require("ai.ui.model_browser.bridge").reproject_current()
			end,
			on_offer = function(context, count)
				local output_app = type(context) == "table" and context.app_id or _cached_app_id
				keystats.record_suggestion(output_app or "Unknown", "llm", math.floor(Monotonic.now_ms()))
				keystats.record_llm_event(output_app or "Unknown", "suggested", { count = count })
			end,
			-- An offer that went unused, with what was shown
			on_dismiss = function(context, shown)
				local output_app = type(context) == "table" and context.app_id or _cached_app_id
				keystats.record_llm_event(output_app or "Unknown", "dismissed", { all_predictions = shown })
			end,
			-- A prediction request answered: how many candidates, and the tokens the backend reported
			on_generation = function(context, info)
				local output_app = type(context) == "table" and context.app_id or _cached_app_id
				keystats.record_llm_event(output_app or "Unknown", "generation", info)
			end,
			on_output = function(text, context)
				local output_app = type(context) == "table" and context.app_id or _cached_app_id
				keystats.record_synthetic_output(output_app, text, "llm",
					math.floor(Monotonic.now_ms()), 0,
					type(context) == "table" and context.input_chars or 0)
				-- The row of the dashboard's AI tab: only an offer the user took has one
				local acceptance = type(context) == "table" and context.acceptance or nil
				if acceptance then
					keystats.record_llm_event(output_app or "Unknown", "accepted", {
						prediction = text, all_predictions = acceptance.all_predictions,
						chosen_index = acceptance.chosen_index, deletes = acceptance.deletes })
				end
			end,
		})
		-- The selected Ollama model is loaded before the first prediction needs it,
		-- as on Windows and macOS. The engine schedules the chain when the AI starts,
		-- resumes or changes model, and stops it with its runtime.
		if require("ai.engine.local_servers.warmup").init({
			scheduler = require("core.events.timer_scheduler"),
			target = prediction_engine.warmup_target,
			request = prediction_engine.warmup_request,
			busy = prediction_engine.is_predicting,
			repair = prediction_engine.repair_model,
			changed = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
		}) then
			require("ai.engine.local_servers.warmup").schedule("startup")
		end
		-- API keys an earlier build wrote in plaintext move to the desktop secret
		-- service in the background: a load never rewrites the file, and waiting
		-- for the next save would keep them in plaintext while nothing changes.
		-- The boot only arms the move; a locked keyring never delays input
		-- readiness (decided by the maintainer on 2026-11-11), and a failure
		-- here costs the migration, never the boot.
		local migration_loaded, migration = pcall(require, "ai.engine.settings.api_key_migration")
		local migration_armed, failure = migration_loaded, migration
		if migration_loaded then
			migration_armed, failure = pcall(function() return migration.init() and migration.start() end)
		end
		if not migration_armed or failure ~= true then
			Logger.error(LOG, "The background move of plaintext API keys was not armed: %s", tostring(failure))
		end
	end

	-- 8.6a) Initialize dynamic hotstrings (@-tag expansions).
	-- 8.7) Define the control-key callback.
	local function handle_control(key_name, detail)
		-- Read first: a chord that starts CapsWord must not end it.
		local caps_word_running = shortcuts and shortcuts.is_enabled() and shortcuts.is_caps_word_active()
		-- Escape stops every running user workflow at once, paused or not; the
		-- key still reaches the application.
		if key_name == "escape" then require("shortcuts.engine.workflows").on_escape() end
		if script_actions.is_paused() or (physical_privacy_admission and not physical_privacy_admission.allowed)
			or secure_focus_guard.blocks_text() then
			keystats.discard_roi()
		else
			keystats.record_roi_key(key_name, detail, secure_focus_guard.current_context(),
				function(word) return engine:is_known_trigger(word) end)
		end
		if user_hotstring_native then user_hotstring_native.observe_input() end
		-- A control key moves or edits the text a dictionary completion was offered for.
		require("dictionary.engine.dictionary_layer").withdraw()
		require("hotstrings.engine.expander.typed_sum").withdraw()
		-- Forwarded document controls retire the AI's old caret independently of
		-- the hotstring word-reset options. Consumed offer chords never get here;
		-- Undo must withdraw before its early return restores the trigger.
		if prediction_engine and (key_name == "backspace" or key_name == "escape"
			or key_name == "home" or key_name == "end" or key_name == "pageup" or key_name == "pagedown"
			or key_name == "up" or key_name == "down" or key_name == "left" or key_name == "right"
			or key_name == "delete" or key_name == "insert" or key_name == "enter") then
			pcall(function() prediction_engine.withdraw() end)
		end
		-- A modifier chord. Two things happen here that could not happen before,
		-- because the hook reported the bare string "shortcut" and dropped which
		-- key it was: the user's own binding runs, and the press is recorded.
		--
		-- Recorded whether or not anything is bound to it. The metrics question is
		-- "what does this person press", and answering it only for the chords the
		-- daemon happens to own would make the dashboard a picture of the driver's
		-- configuration rather than of the user's habits.
		if key_name == "shortcut" and type(detail) == "table" then
			local mods = type(detail.mods) == "table" and detail.mods or {}
			local key = keyboard_shortcuts.collision_identity(detail.key)
			local edits_text = false
			-- These standard edits change text or selection without on_char input.
			-- Readline caret and text edits also invalidate a terminal's old completion.
			-- Conservatively retire terminal Alt word commands too; combined chords
			-- and AltGr text retain their existing handling.
			-- The application's own undo brings an erased text back: the user keeps it.
			if _undoable and _undoable.erased and key == "z" and mods.ctrl then
				require("hotstrings.engine.expander.reminder").declined(_undoable)
			end
			-- Withdraw before dispatch so a bound action can start its own request.
			if prediction_engine and ((mods.ctrl and not (mods.alt or mods.meta or mods.altgr)
				and (key == "v" or key == "z" or (not mods.shift and (key == "x" or key == "y" or key == "a"
					or (WordReset.is_terminal_app(_cached_app_id) and (key == "u" or key == "h" or key == "k" or key == "w"
						or key == "b" or key == "f" or key == "e" or key == "d" or key == "t"
						or key == "p" or key == "n" or key == "j" or key == "m"))))))
				or (mods.alt and not (mods.ctrl or mods.meta or mods.altgr or mods.shift)
					and WordReset.is_terminal_app(_cached_app_id) and (key == "b" or key == "f" or key == "d"))) then
				pcall(function() prediction_engine.withdraw() end)
				edits_text = true
			end
			secure_focus_guard.blocks_text()
			-- A paused driver records no typing metrics (EDD-1), as macOS and
			-- Windows drop them while paused.
			local chord = not script_actions.is_paused() and keyboard_shortcuts.chord_name(detail) or nil
			if chord then
				keystats.record_shortcut(_cached_app_id or "Unknown", chord,
					math.floor(Monotonic.now_ms()))
			end
			-- The same master switch gates CapsWord and every menu operation. It must
			-- also gate modifier chords; otherwise "Shortcuts off" still opens ChatGPT
			-- and runs the user's assignments while claiming the feature is disabled.
			-- A pause and dry-run gate them the same way, a slot bound to a script
			-- action included (SCD-1): only the AltGr script chords stay live, they
			-- are how the user resumes, including after « Disable all ».
			local shortcuts_on = shortcuts ~= nil and shortcuts.is_enabled()
			pcall(keyboard_shortcuts.dispatch, detail, {
				only_script = opts.dry_run or script_actions.is_paused() or not shortcuts_on,
			})
			-- Paste, cut, undo and the terminal's line edits change the text by an
			-- amount nothing here knows: the AI context no longer describes the field.
			-- Forgotten after the dispatch, so a bound action's own request has read it.
			if edits_text then engine:forget_ai_context() end
		end
		if script_actions.is_paused() then return end
		-- A key that types nothing or a shortcut ends CapsWord as its checkbox
		-- says; any of them keeps it awake.
		if caps_word_running then shortcuts.caps_word_observe_control(key_name, detail) end
		-- A control key is a keystroke too: the idle pause is measured from it.
		-- Whatever it does to the buffer follows, so its verdict is not needed.
		WordReset.observe_key(math.floor(Monotonic.now_ms()))
		-- Modified Tab (Alt+Tab, Ctrl+Tab) reaches the control callback rather
		-- than on_char. It can cross a privacy boundary just as bare/Shift+Tab can.
		if key_name == "tab" then
			secure_focus_guard.invalidate()
			engine:navigated()
			return
		end

		-- A physical Backspace is a manual correction for the metrics. It arrives
		-- here and never as text, so nothing recorded it and the error counts saw
		-- only a hotstring's own deletions. Admitted like a character: the press's
		-- own privacy verdict, or the current one for an auto-repeat, which
		-- publishes no physical transition. Recorded before the undo below, which
		-- returns: the press deleted a character whatever the daemon does next.
		-- Escape, the arrows, the navigation and function keys go the same way:
		-- each is a marker of the typing ledger and closes its row, as on
		-- Windows and macOS (keystats.row_marker).
		-- The code table is required here, not at file scope: main() and this
		-- callback sit near LuaJIT's 60-upvalue limit.
		local marker = keystats.row_marker(key_name, detail)
		if key_name == "backspace" or marker then
			local admission = physical_privacy_admission
			physical_privacy_admission = nil
			local admitted
			if admission and require("platform.input.evdev_codes").CONTROL_NAME_OF[admission.code] == key_name then
				admitted = admission.allowed
			else
				admitted = not secure_focus_guard.blocks_text()
			end
			if admitted then
				local app_id = _cached_app_id or "Unknown"
				if keystats.is_unrecorded_app(app_id) then
					keystats.suppress()
				else
					keystats.unsuppress()
				end
				if marker then
					keystats.record_marker(app_id, marker, math.floor(Monotonic.now_ms()), admission and admission.code)
				else
					keystats.record_correction(app_id, math.floor(Monotonic.now_ms()))
				end
			end
		end

		-- A Backspace under Ctrl, Alt or Super deletes a word (or undoes, in some
		-- applications): how much text went is unknown. It must neither undo an
		-- expansion, whose erase count assumes one character went, nor edit the
		-- buffer by one character; it restarts the buffer, at a word start for
		-- Ctrl+Backspace (the caret is where the deleted word began) and at an
		-- unknown position otherwise, as Windows and macOS do.
		local mods = type(detail) == "table" and type(detail.mods) == "table" and detail.mods or {}
		local one_character = key_name == "backspace" and not (mods.ctrl or mods.alt or mods.meta)

		-- Undo: a Backspace immediately after an expansion puts the trigger back.
		--
		-- The arithmetic is off by one on purpose. Under a grab the Backspace was
		-- re-emitted to the application BEFORE this callback ran, so it has already
		-- removed one character of the replacement; the erase here has to cover
		-- what is left. Counted in user-perceived characters, the unit one
		-- Backspace deletes: "N'T" is three characters and four bytes, and an
		-- emoji with a skin tone, a ZWJ sequence, a flag or an accent typed as a
		-- combining mark is one character of several code points, which GTK
		-- deletes whole (run_hotstring_fields_live.lua). Counting bytes or code
		-- points ate the characters before the expansion.
		--
		-- An end-char expansion replays its terminator after the replacement
		-- ("adn " → "ADN "), so THAT is what the Backspace removed, and the whole
		-- replacement is still on screen. Counting the replacement alone left its
		-- first character behind: "adn " then Backspace read "Aadn".
		--
		-- What comes back is the shared rule's (hotstrings.engine.backspace_restore):
		-- the trigger without a final magic key, then the replayed terminator, so
		-- "adn " gives "adn " back and "td★" gives "td". The undo lasts
		-- hotstrings.backspace_restore_window_ms after the commit, inclusive; a
		-- later Backspace is an ordinary one and edits the buffer below.
		local after_space = nil
		if one_character and _undoable and _undoable.magic_key_space then
			-- It removed the driver's own space: the next one follows the expansion.
			after_space = require("hotstrings.engine.expander.magic_key_space").backspaced(_undoable, Monotonic.now_ms())
			_undoable = nil
		end
		local BackspaceRestore = require("hotstrings.engine.backspace_restore")
		local Reminder = _undoable and _undoable.erased and require("hotstrings.engine.expander.reminder")
		if one_character and _undoable and not opts.dry_run
			and BackspaceRestore.within_window(_undoable.committed_ms, Monotonic.now_ms(),
				Reminder and Reminder.DISPLAY_MS or WordReset.backspace_restore_window_ms()) then
			-- The original expansion owns both the field and its privacy policy.
			-- Focus/log/clipboard callbacks can retire the global Undo while this
			-- operation is in progress, so read only this captured commit record.
			local undo = _undoable
			_undoable = nil
			local restored = BackspaceRestore.restored_text(undo.trigger, undo.magic_key, undo.replayed)
			local remaining = injector.caret_steps(undo.replacement .. (undo.replayed or ""))
			if undo.erased then restored, remaining = Reminder.undo(undo) end
			if restored == "" then
				-- The repeat key's lone magic key: the Backspace already removed the
				-- repeated character and nothing else comes back ("po★" -> "poo" ->
				-- "po"). The buffer reads "po" again, so ★ repeats the o once more.
				Logger.info(LOG, "Undo: the trigger was the magic key alone, nothing to restore.")
				engine:restore(undo.buffer_before, undo.boundary_before, math.floor(Monotonic.now_ms()))
				return
			end
			if remaining >= 1 then
				-- The trigger is typed text: its length is the diagnostic, not its
				-- content, and a private one gives not even that (Windows, macOS).
				if undo.is_private then
					Logger.info(LOG, "Undo: restoring a private trigger (content withheld).")
				else
					Logger.info(LOG, "Undo: restoring the trigger (%d char(s)).",
						utf8.len(restored) or #restored)
				end
				local ok_delivery, delivery = pcall(injector.inject, remaining - 1, restored,
					undo.is_private, nil, undo.destination)
				local restored_ok = ok_delivery and type(delivery) == "table" and delivery.ok == true
				-- The buffer reads the line again: what preceded the trigger, then the
				-- restored text, from the word start the trigger was typed at. The
				-- trigger key typed next expands at once ("adn★", Backspace, "★"
				-- gives "ADN"); a restored terminator ends the word, and deleting it
				-- leaves "adn" for the next terminator to fire. A word-start rule
				-- typed after a trigger restored without a terminator continues that
				-- word, so it cannot fire inside it. A refused restore leaves the
				-- line unknown.
				if restored_ok then
					engine:restore(undo.buffer_before .. restored, undo.boundary_before,
						math.floor(Monotonic.now_ms()))
					require("hotstrings.engine.expander.undo_record").undone(undo, restored)
				else
					engine:reset(false, nil, nil, "gone")
				end
				if not restored_ok then
					Logger.error(LOG, "Undo: the trigger was not restored: %s.",
						tostring(ok_delivery and type(delivery) == "table" and delivery.error or delivery))
				end
				return
			end
		end
		_undoable = after_space
		if one_character and require("dictionary.engine.daemon_start").take_back() then return end

		-- Backspace edits the buffer as it edited the text. An arrow and a
		-- shortcut follow hotstrings.arrow_resets_word, shortcut_resets_word or,
		-- for a chord a tap-hold produced, tap_hold_resets_word: a new word when
		-- on, the word kept when off. Ctrl+Backspace always starts a word. Every
		-- other control key (Alt+Backspace included) moves the caret by an
		-- unknown amount, so what follows is not known to start a word; Escape
		-- leaves it where it was.
		local effect = "edited"
		if one_character then
			-- The typography layer keeps what it took from the buffer: it is told
			-- which character went, or that the buffer had none left to give.
			local erased = engine:current_buffer():match("[%z\1-\127\194-\244][\128-\191]*$")
			require("dictionary.engine.dictionary_layer").erased()
			engine:backspace()
			require("hotstrings.engine.dynamic.typography.layer").erased(erased, engine:buffer_length() == 0)
		else
			effect = WordReset.apply_control(engine, key_name, detail, _cached_app_id)
		end
		Logger.debug(LOG, "Control key '%s' — buffer %s.", key_name, effect)
	end
	local on_control = input_capture_gate.guard(handle_control)
	-- Copy and paste chords the application receives, for events_clipboard
	-- (keystats.clipboard_events). The driver's own injected chords come from
	-- its virtual device, which the hook never reads, so only the user's count.
	local function observe_clipboard_chord(key_name, detail)
		local mods = type(detail) == "table" and type(detail.mods) == "table" and detail.mods or {}
		local key = key_name
		if key_name == "shortcut" then key = keyboard_shortcuts.collision_identity(detail.key) end
		-- Required here, not at the top: main() is at LuaJIT's 60-upvalue limit.
		local action = require("metrics.engine.capture.clipboard_events").classify_chord(key, {
			primary = mods.ctrl == true, shift = mods.shift == true, alt = mods.alt == true,
			other = mods.meta == true or mods.altgr == true,
		})
		if not action then return end
		local excluded = script_actions.is_paused()
			or (physical_privacy_admission ~= nil and not physical_privacy_admission.allowed)
			or secure_focus_guard.blocks_text() == true or input_capture_gate.blocks_text() == true
		keystats.record_clipboard_chord(_cached_app_id or "Unknown", action, math.floor(Monotonic.now_ms()), excluded)
	end
	do
		local guarded_control = on_control
		on_control = function(key_name, detail)
			observe_clipboard_chord(key_name, detail)
			return guarded_control(key_name, detail)
		end
	end

	-- 8.7b) A pointer click moves the caret.
	--
	-- Every character in the buffer describes text at a position the user has
	-- just left, so an expansion after a click would fire against a line that is
	-- no longer under the cursor — and erase characters belonging to whatever is
	-- there now. The pointer is watched, never grabbed.
	-- Wrap the selection when a wrap symbol is typed over it. Decided in the
	-- consumption callback below, so the symbol never reaches the application
	-- when it wraps; see shortcuts/engine/wrap_on_type.lua for the probe.
	local wrap_on_type = require("shortcuts.engine.wrap_on_type").new({
		context_epoch = shortcuts and shortcuts.wrap_selection_epoch,
		is_active = function()
			return shortcuts ~= nil and shortcuts.is_enabled()
				and shortcuts.configuration_admitted()
				and shortcuts.is_wrap_on_type_enabled()
				and not script_actions.is_paused()
				and not secure_focus_guard.blocks_text()
				and not input_capture_gate.blocks_text()
		end,
		get_pair = function(char) return shortcuts and shortcuts.get_wrap_pair(char) or nil end,
		read_primary = require("clipboard.adapters.clipboard").read_primary,
		type_text = function(text, owner, on_payload_attempt)
			if opts.dry_run then return false end
			if type(owner) ~= "table" or type(owner.current) ~= "function"
				or type(owner.cached) ~= "function" then return false end
			local current, cached = owner.current, owner.cached
			if not current() then return false end
			local destination = secure_focus_guard.capture_text_owner()
			if not destination or not current() then return false end
			local function retained(check)
				return owner.current == current and owner.cached == cached and check()
			end
			local publication = {
				current = function() return retained(current) and destination.current() and retained(current) end,
				cached = function() return retained(cached) and destination.cached() and retained(cached) end,
			}
			local attempted = false
			local injected, result = pcall(injector.inject, 0, text, true, nil, publication, function()
				attempted = true
				if type(on_payload_attempt) == "function" then on_payload_attempt() end
			end)
			if injected and type(result) == "table" then attempted = attempted or result.payload_attempted == true end
			if (attempted or (injected and type(result) == "table" and result.ok == true)) and publication.current() then
				-- Invalidate the original caret state only while it is still owned;
				-- a reentrant focus change may already have a successor buffer.
				_undoable = nil
				engine:reset(false)
			end
			if not injected then error(result, 0) end
			return type(result) == "table" and result.ok == true, attempted
		end,
	})
	privacy_owners.end_wrap_selection = wrap_on_type.end_selection_window

	-- The script-management chords (AltGr + Enter, Backspace, Delete, Escape),
	-- shared by the three drivers: a chord whose slot runs an action runs it on
	-- the next loop tick and never reaches the application; an unassigned slot,
	-- the switch off or, while paused, any action outside script management
	-- leave the chord to it. They follow no feature switch but their own, so a
	-- paused daemon can always be resumed from the keyboard.
	local script_chords = require("shortcuts.engine.script_chords")
	script_chords.init({
		pause_epoch = script_actions.pause_epoch,
		is_paused = function() return opts.dry_run or script_actions.is_paused() end,
		defer = function(fn) return event_loop.defer(fn) end,
	})

	-- The number-row tap keys: a plain press of one the user assigned runs its
	-- action on the next loop tick and never reaches the application. Decided in
	-- the consumption callback below, before wrap-on-type sees the key.
	local tap_keys = require("shortcuts.engine.tap_keys")
	tap_keys.init({
		pause_epoch = script_actions.pause_epoch,
		is_active = function(action)
			return shortcuts ~= nil and shortcuts.is_enabled() and not script_actions.is_paused()
				and (action == nil or not opts.dry_run or require("shortcuts.engine.script_actions").runs_while_paused(action))
		end,
		defer = function(fn) return event_loop.defer(fn) end,
	})

	-- The ★ key's physical source for its Super+★ slot: what each grabbed key
	-- types at its base level, a key a tap owner holds being no direct source.
	-- Required inline: main() sits at LuaJIT's upvalue limit.
	require("shortcuts.engine.star_key_source").init({
		input_source_receipt = keyboard_hook.physical_source_receipt,
		direct_source_admitted = function(code)
			if TapHold.is_active() then
				local native = require("tap_hold.engine.engine").KEY_CODES
				for id, key in pairs(TapHold.keys()) do
					if native[id] == code and key.enabled ~= false then return false end
				end
			end
			if shortcuts and shortcuts.is_enabled() and not script_actions.is_paused() then
				for _, key in ipairs(tap_keys.keys()) do
					if key.linux == code and tap_keys.get_action(key.id) ~= "none" then return false end
				end
			end
			return true
		end,
	})

	-- The layout emulation: each grabbed press types what the [layout] chosen
	-- layout types there, over the session's own XKB layout, as on Windows.
	-- Required inline: main() sits at LuaJIT's upvalue limit.
	require("layouts.engine.registry.emulation").start({
		injector = injector,
		is_paused = function() return script_actions.is_paused() end,
		dispatch_char = function(char, code) on_char(char, code) end,
		dry_run = opts.dry_run == true,
		-- What a layout's own repeat and magic keys read: the hotstrings' buffer.
		typed_text = function() return engine:current_buffer() end,
	})
	-- apply-x11 lasts for the X session and Hyprland's runtime layout until its
	-- configuration is read again: the layout chosen in an earlier session is
	-- selected again (the layout manager records it). Required inline, as above.
	-- A Hyprland configuration reload puts the file's layout back: the recorded
	-- one is selected again on each (layouts/engine/hyprland_reload_watch.lua).
	if opts.dry_run ~= true then
		local LayoutRegistry = require("layouts.engine.registry.registry")
		LayoutRegistry.restore_session_selection()
		LayoutRegistry.watch_session_reloads()
	end
	-- KWin switches the active layout without a new keymap: each switch the KDE
	-- keyboard daemon announces resolves the keymap again on the layout now
	-- active (layouts/engine/kde_layout_watch.lua). A keymap override is fixed.
	local SessionDisplay = require("core.ui.engine.display_server")
	if opts.keymap == nil and SessionDisplay.is_wayland() and SessionDisplay.desktop_is("kde") then
		require("layouts.engine.kde_layout_watch").start(function()
			local refresh, set_layout = keyboard_layout.refresh, keyboard_hook.set_layout
			local function selected_map_current()
				return package.loaded["layouts.adapters.keyboard_layout"] == keyboard_layout
					and keyboard_layout.refresh == refresh and opts.keymap == nil
			end
			if not keyboard_hook.refresh_capture(opts.layout, function()
				return selected_map_current() and set_layout(opts.layout) == true
					and selected_map_current() and refresh(nil) == true
			end, selected_map_current) then
				Logger.error(LOG, "The layout KDE switched to is not followed — capture was not published.")
			end
		end)
	end

	local function on_click(code)
		-- A physical button press ends a gesture's click hold, as Windows' mouse
		-- down subscribers do (GSX-001). A finger landing on the touchpad is no
		-- button: it is how the held button drags.
		if gestures and InputEvent.is_pointer_button(code) then gestures.release_clicks_on_activity() end
		keystats.discard_roi()
		TapHold.observe_copy_activity()
		require("shortcuts.engine.sequences").on_pointer()
		-- PRIMARY's baseline belongs to the pre-navigation selection. Its reader
		-- checks fresh privacy first; actual wrapping remains gated after settle.
		wrap_on_type.on_pointer_down()
		-- The press's own withdrawal: a touch's tap is still counted in the
		-- field it began in (tap-click-touch-context).
		keystats.withdraw_for_pointer(secure_focus_guard.invalidate)
		-- A click may clear or move the selection a tone step would replace.
		if prediction_engine then prediction_engine.drop_tone("pointer click") end
		-- The clicked caret is not where a dictionary completion was offered.
		require("dictionary.engine.dictionary_layer").withdraw()
		require("hotstrings.engine.expander.typed_sum").withdraw()
		-- The guard above emptied the buffer at an unknown position; with
		-- hotstrings.click_resets_word a word-start hotstring still fires there.
		local at_word_start = WordReset.click_resets_word()
		_navigation.last = at_word_start
		-- A click is a navigation for the AI context, whatever the word option says.
		engine:reset(at_word_start, nil, "navigation", "elsewhere")
		Logger.debug(LOG, "Pointer click — text privacy state invalidated, buffer reset (word start: %s).",
			tostring(at_word_start))
	end
	if gestures then gestures.set_click_observer(on_click) end

	-- A pointer event of a checked kind ends CapsWord: the hand has left the
	-- keyboard. The hook reports every press of an observed pointer, every touch
	-- report, every EV_REL report (a movement or a wheel turn) and each report's
	-- closing frame, so this returns at once while CapsWord is off.
	-- The metrics count clicks, wheel turns and distance from the same stream.
	-- The manager names the pointer kind: main() is at LuaJIT's 60-upvalue limit.
	local function on_pointer_event(kind_of_event, code, value, source, at_us)
		-- A touch report ends CapsWord when a finger landed, and feeds the
		-- tap-to-click count; its coordinate change also arrives as absolute_motion.
		if shortcuts then shortcuts.caps_word_observe_touch(kind_of_event, code, value, source) end
		if kind_of_event == "contact" then keystats.record_pointer(kind_of_event, code, value, source); return end
		if wpm_widget then wpm_widget.observe_pointer(kind_of_event, value, Monotonic.now_ms() / 1000) end
		-- An absolute coordinate is no distance in the relative units the metrics count.
		if kind_of_event ~= "absolute_motion" then keystats.record_pointer(kind_of_event, code, value, source, at_us) end
		if kind_of_event == "frame" or kind_of_event == "reset" or kind_of_event == "dropped" then return end
		-- Motion, a wheel turn or a touchpad coordinate is user activity: a
		-- pending prediction stops (a zero-distance report is none). Presses
		-- already cancel through on_click.
		if prediction_engine and ((kind_of_event == "motion" and value ~= 0)
			or kind_of_event == "absolute_motion") then
			prediction_engine.note_user_activity("pointer " .. kind_of_event)
		end
		if not (shortcuts and shortcuts.is_caps_word_active()) then return end
		shortcuts.caps_word_observe_pointer_event(kind_of_event, code)
	end

	-- Text the daemon types itself (an expansion, the magic key's result, a
	-- send_text, a consumed key typed in its place) never reaches on_char: the
	-- injector reports it, and a checked delimiter in it ends CapsWord as if it
	-- had been typed. This daemon is the observer's one owner; a restarted
	-- session replaces the previous session's observer.
	injector.set_output_observer(nil)
	if not injector.set_output_observer(function(text, physical_input)
		if physical_input ~= true then keystats.discard_roi() end
		if shortcuts and shortcuts.is_enabled() and shortcuts.is_caps_word_active() then
			shortcuts.caps_word_observe_text(text)
		end
	end, keystats.discard_roi) then
		Logger.error(LOG, "CapsWord cannot observe the text the daemon types; injected delimiters will not end it.")
	end

	-- 8.7b) Restore the word-delimiter choices.
	--
	-- The shared catalogue keeps them in memory only, so without this every
	-- delimiter the user switched came back to its default at the next start, and
	-- the feature exists precisely so a user can say "expand on ★ and nothing
	-- else". They are config.toml leaves (modules/hotstrings/terminator_settings),
	-- carried over once from the storage.json keys earlier builds used (8.0), so
	-- the hotstrings scope restores and clears them with the other settings.
	local terminator_settings = require("hotstrings.engine.matcher.terminator_settings")
	terminator_settings.load()

	-- 8.8) Start the keyboard hook adapter, in INTERCEPT mode by default.
	--
	-- Observe mode does not grab the device, so every physical keystroke reaches
	-- the application in real time no matter what the daemon is doing. During the
	-- erase-then-type window of an expansion the user's next keys interleave with
	-- the synthetic backspaces and the replacement, and the screen ends up
	-- scrambled non-deterministically — the "abcd" -> "acd" corruption. The
	-- injector's queue (_begin/_queue/_end_injection) only does anything once the
	-- daemon OWNS the output stream, which is what the grab buys.
	--
	-- What makes this affordable: the channel opened immediately below. Under a
	-- grab the daemon is the only remaining path to the application, so every
	-- physical event it consumes has to be put back — and the fallback does that
	-- by forking `ydotool key` ONCE PER EVENT, on the input path. Writing struct
	-- input_event straight to /dev/uinput is what a grab can pay for; a fork per
	-- keystroke is not, which is why the open is a precondition of the start
	-- below and not an optimization applied later.
	--
	-- The two daemons are coordinated through names, not luck: the generated
	-- remap config excludes our uinput device by exact name, and device_finder
	-- asks for the remap daemon's output device before it ranks anything else. So
	-- the grab lands on the stream carrying POST-remap keycodes — the same ones
	-- the application receives — and neither daemon can grab the other's output.
	-- STILL UNVERIFIED ON HARDWARE. `--no-grab` restores the old behavior without
	-- a rebuild, which is why that flag exists — but observe mode is a
	-- known-corrupting default, so it is the escape hatch and not the norm.
	-- Open the non-forking re-emit channel BEFORE the grab, never after. The
	-- ordering is the whole point: between a grab and an open channel the daemon
	-- owns the keyboard and can only give keys back one fork at a time, which is
	-- the state the grab was held back for in the first place.
	-- Admit graceful terminal signals before acquiring output or grabbing input.
	-- A partial installation owns its close debt until the native callbacks run.
	do
		local installed, signal_error = install_signal_handlers()
		if installed ~= true then
			pcall(Logger.error, LOG, "Signal handler admission refused: %s.", tostring(signal_error))
			shutdown.request("signal handler startup refused", "signal handler startup refused")
			if shutdown.is_pending() then
				event_loop.run({ onIdle = shutdown.poll, onPeriodic = shutdown.poll, periodSec = 0.25 })
			end
			if shutdown.is_pending() then error("Startup signal cleanup remains unacknowledged", 0) end
			error("Native signal handlers unavailable; refusing input capture", 0)
		end
	end
	-- Native constructors may deliver quit/TERM before committing their handles.
	-- Keep shutdown visible while parking cleanup until those frames return.
	privacy_owners.startup = { token = assert(shutdown.begin_preparation()), await_retirement = event_loop.run }
	privacy_owners.finish_startup = function(reason)
		if reason and not shutdown.is_requested() then shutdown.request(reason, reason) end
		if privacy_owners.startup.token then
			local token = privacy_owners.startup.token
			privacy_owners.startup.token = nil
			if not shutdown.finish_preparation(token) then error("Startup preparation ownership refused", 0) end
		end
		if shutdown.is_requested() then
			if shutdown.is_pending() then
				privacy_owners.startup.await_retirement({ onIdle = shutdown.poll, onPeriodic = shutdown.poll, periodSec = 0.25 })
			end
			if shutdown.is_pending() then error("Startup native cleanup remains unacknowledged", 0) end
			if injector.close_fast_channel() ~= true then error("Startup output retirement remains unacknowledged", 0) end
		end
	end
	privacy_owners.startup_checkpoint = function()
		if not shutdown.is_requested() then return true end
		privacy_owners.finish_startup()
		return false
	end
	if not privacy_owners.startup_checkpoint() then return end
	local fast_channel_ready = injector.open_fast_channel()
	if not privacy_owners.startup_checkpoint() then return end
	Logger.info(LOG, "Output channel: /dev/uinput %s (keystrokes are injected directly, not through ydotool).",
		fast_channel_ready and "open" or "unavailable")
	if not fast_channel_ready and opts.grab then
		-- Fail here, loudly, rather than three layers down as "no hotstrings
		-- happen". A grab with no way to put keys back is a dead keyboard, and the
		-- reason is almost always one the user can act on: /dev/uinput needs the
		-- uinput group and the module loaded. Silence used to be the answer to all
		-- three of "wrong permissions", "module absent" and "no FFI".
		Logger.error(LOG, "Cannot open /dev/uinput — refusing to grab the keyboard.")
		-- The status the access report returns, as at every other access check:
		-- the uinput group or module only arrives with a new session or boot.
		startup_refusal_status = require("platform.input.access").report({
			i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n"),
			notifier = notifier, tray = opts.tray and tray_menu or nil },
			"/dev/uinput cannot be opened for writing (uinput group or module missing)")
		error("Fast output unavailable; refusing input capture", 0)
	end

	-- Resolve the OUTPUT layout before the first expansion can fire. This is the
	-- inverse of the capture layout and a different question entirely: capture
	-- turns a keycode into the character the user typed, injection turns a
	-- character into the keycode that produces it under THEIR layout. Without it
	-- every accented replacement is typed as whatever the US layout would put on
	-- that key, which is the defect ydotool has never been able to fix. The
	-- magic key's default already read the keymap at boot: a layout still
	-- current on the desktop source is not dumped a second time.
	if not keyboard_layout.refresh_unless_current(opts.keymap) then
		Logger.warn(LOG, "Layout unresolved — read again before the keyboard is grabbed.")
	end
	if not privacy_owners.startup_checkpoint() then return end
	require("shortcuts.engine.sequences_start").start({
		defer = event_loop.defer, gestures = gestures, app = function() return _cached_app_id end,
		dry_run = opts.dry_run, paused = script_actions.is_paused, blocks_text = input_capture_gate.blocks_text,
		enabled = function() return shortcuts ~= nil and shortcuts.is_enabled() == true end,
	})
	-- A chord bound to a keyboard slot is claimed here, before the hook forwards
	-- it, so the application never sees a chord Ergopti runs. An offered
	-- prediction's own digit chord is contextual and outranks a binding; both run
	-- before the layout emulation, as Windows runs a slot before its layout chord
	-- and macOS lets the digit accept (ILL-001, ILL-002).
	-- The press is recorded for the metrics exactly as the control callback
	-- records a forwarded chord, and the typing buffer is left alone because the
	-- key never reached the application (the gesture path runs actions the same way).
	-- Dry-run refuses before the hook claims a chord, and again at deferred
	-- delivery through the live master gate. No slot runs through it, a script
	-- action included (SCD-1); the AltGr script chords are their own consumer.
	local function consume_bound_chord(detail)
		local shortcuts_on = shortcuts ~= nil and shortcuts.is_enabled()
		-- Under an emulated layout a slot follows the emulated letter, as on
		-- Windows: Ctrl on the key typing « a » is the ctrl+a slot (ILX-001).
		local emulated_key = require("layouts.engine.registry.emulation").chord_key(detail)
		if emulated_key then
			local offered = {}
			for field, value in pairs(detail) do offered[field] = value end
			offered.key = emulated_key
			detail = offered
		end
		local consumed = keyboard_shortcuts.consume(detail, {
			pause_epoch = script_actions.pause_epoch,
			only_script = opts.dry_run or script_actions.is_paused() or not shortcuts_on,
			defer = function(fn) return event_loop.defer(fn) end,
			admission = function()
				return { master = not opts.dry_run and shortcuts ~= nil and shortcuts.is_enabled() == true and shortcuts.configuration_admitted(),
					paused = script_actions.is_paused() == true, inhibited = input_capture_gate.blocks_text() == true }
			end,
		})
		if not consumed then return false end
		-- A paused driver records no typing metrics (EDD-1).
		local chord = not script_actions.is_paused() and keyboard_shortcuts.chord_name(detail) or nil
		if chord then
			keystats.record_shortcut(_cached_app_id or "Unknown", chord, math.floor(Monotonic.now_ms()))
		end
		return true
	end
	local on_consume = input_capture_gate.guard(function(detail)
		-- AltGr+the resync key in a game: game mode is back (game_keys_focus).
		if require("layouts.engine.game_keys_focus").consume_resync(detail) then return true end
		if script_chords.on_key(detail) then return true end
		-- A game in game mode gets its keys as they are: no shortcut, tap key,
		-- AI chord or emulation of Ergopti reads them.
		if require("layouts.engine.game_keys_focus").gaming(detail.code) then return false end
		-- A double tap or a chord sequence (ADR 013) claims its steps before any other shortcut.
		if require("shortcuts.engine.sequences").on_key(detail) then return true end
		-- Ctrl+é as Ctrl+C on a layout whose accents are not shortcut letters,
		-- under the Shortcuts master like the keyboard slots, on the keys whose
		-- chords no emulated layout decides, as on Windows.
		local accented, accented_repeat = require("shortcuts.engine.accented_shortcuts").on_key(detail, {
			active = function()
				return not opts.dry_run and not script_actions.is_paused() and shortcuts ~= nil
					and shortcuts.is_enabled() == true and input_capture_gate.blocks_text() ~= true
			end,
			emulating = function(event) return require("layouts.engine.registry.emulation").owns_chord(event) end,
			defer = function(fn) return event_loop.defer(fn) end,
			press = function(combo) return (require("gestures.engine.combo_emitter").press(combo)) end,
		})
		if accented then
			return { consume = true, repeat_callback = input_capture_gate.guard(accented_repeat) }
		end
		if tap_keys.on_key(detail) then
			-- This consumed press never reaches the ordinary selection consumer.
			-- Retire its old PRIMARY window before the deferred action can run.
			wrap_on_type.end_selection_window()
			return true
		end
		-- A dictionary completion on screen takes a bare Tab before the AI's chords.
		if require("dictionary.engine.dictionary_layer").handle_shortcut(detail)
			or require("hotstrings.engine.expander.typed_sum").handle_shortcut(detail) then return true end
		if prediction_engine
			and type(prediction_engine.handle_shortcut) == "function"
			and prediction_engine.handle_shortcut(detail) == true then
			return true
		end
		-- A key the tooltip did not own is user activity: a pending prediction
		-- stops before the typing path arms the next pause.
		if prediction_engine then prediction_engine.note_user_activity("keystroke") end
		if consume_bound_chord(detail) then return true end
		-- Enter ends the line without the space after a magic-key expansion.
		if _undoable and _undoable.magic_key_space
			and require("hotstrings.engine.expander.magic_key_space").before_enter(detail, _undoable, engine,
				function(destination) return injector.inject(1, "", false, nil, destination).ok == true end) then
			_undoable = nil
		end
		-- Enter, Tab and the shortcut that sends correct the last word before they reach the application.
		require("dictionary.engine.daemon_start").before_key(detail)
		-- The layout emulation, after the actions the user bound on a key.
		local emulated, emulated_repeat, emulated_release, emulated_hold = require("layouts.engine.registry.emulation").on_key(detail)
		if emulated then
			-- Typed in the key's place: like a re-emitted key, it ends a selection.
			wrap_on_type.end_selection_window()
			if emulated_repeat == nil then return true end
			-- A held key of the layout source emulation (a custom modifier, a tap-hold)
			-- owns its release, unguarded: a lost release would leave it held. A key
			-- the emulation holds on the wire (« Touches de jeu ») is the hook's to
			-- release, whatever the gate says.
			return { consume = true, repeat_callback = input_capture_gate.guard(emulated_repeat),
				release_callback = emulated_release, hold_code = emulated_hold and emulated_hold.code or nil,
				after_hold = emulated_hold and input_capture_gate.guard(emulated_hold.after) or nil }
		end
		return wrap_on_type.on_key(detail) == true
	end)
	-- Bind the same privacy owner for both ends of a physical measurement.
	local hold_token = keystats.hold_accounting_token
	local function hold_admission()
		if keystats.hold_accounting_token ~= hold_token
			or script_actions.is_paused() or input_capture_gate.blocks_text() then return nil end
		return hold_token()
	end
	local function handle_hold(scancode, held_ms, source)
		if capture_owned_scancodes[scancode] then
			capture_owned_scancodes[scancode] = nil
			return
		end
		if secure_focus_guard.blocks_text() then return end
		if keystats.media_id(scancode) then
			keystats.record_media_release(scancode, keyboard_hook.source_device_identity(source), held_ms)
			return
		end
		keystats.record_hold(_cached_app_id or "Unknown", scancode, held_ms)
	end
	local on_hold = input_capture_gate.guard(handle_hold, function(scancode)
		capture_owned_scancodes[scancode] = nil
	end)

	-- 8.8b) Initialize i18n (loads persisted locale, enables ★ substitution).
	--
	-- BEFORE the tray, and this ordering is the whole point. init() is what reads
	-- the locale the user chose; until it runs, i18n answers in the default, which
	-- is French. Running it after section 8.9 meant the first tray a non-French
	-- user ever saw was drawn entirely in French, and stayed that way until
	-- something happened to rebuild the menu.
	local ok_i18n, i18n_mod = pcall(require, "core.i18n.engine.i18n")
	if ok_i18n and i18n_mod then
		i18n_mod.init()
		-- Every localized label shows the magic key « ★ (ù) », never a bare ★
		-- for another character nor that character alone (the shared rule).
		-- Read on every lookup rather than captured once, so changing the key
		-- from the menu relabels the 21 locales without a restart.
		i18n_mod.set_display_provider(MagicKey.display_text)
	end


	-- The focus poll runs four times a second: on X11 it asks the server inside
	-- this process (libxcb) instead of forking xdotool twice per poll.
	if window_info and type(window_info.use_native_x11) == "function" then window_info.use_native_x11() end
	-- What the metrics read from the desktop session, bound before the tray is
	-- built: its Metrics submenu names each source this session lacks, and a tray
	-- drawn first showed the unbound tracker's raw placeholder.
	require("metrics.engine.system.session_sources").bind({ window_info = window_info, keystats = keystats,
		system_metrics = system_metrics, now_ms = Monotonic.now_ms })

	BootProfiler.stage_done("callbacks")
	-- 8.9) Start the tray menu if requested.
	BootProfiler.stage("tray")
	if opts.tray and tray_menu then
		Logger.info(LOG, "Tray icon requested — starting.")
		-- GTK, libayatana-appindicator, lgi and WebKitGTK are the host's (owned
		-- runtimes, SYS): a missing one is named here rather than leaving an
		-- invisible daemon or windows that never open.
		local refusal = require("core.ui.engine.gui_stack").check_at_start({ i18n = ok_i18n and i18n_mod or nil, notifier = notifier,
			-- The tray then grays the rows whose window cannot open, naming why.
			on_windows_missing = require("core.ui.engine.gui_stack").record_windows_missing })
		if refusal then os.exit(refusal) end
		if not tray_menu.start() then
			Logger.error(LOG, "The tray icon could not be created.")
		else
			-- libayatana creates its icon whether or not a panel shows it: GNOME
			-- without its AppIndicator extension showed nothing and said nothing
			-- (TRAY-03). The check reads the session once the panel had its time.
			require("tray.host_check").schedule({
				probe = require("tray.adapters.status_notifier_host").probe,
				i18n = require("core.i18n.engine.i18n"), logger = Logger, tray = tray_menu, notifier = notifier,
				timings = require("core.timing.engine.timings"),
				after = function(seconds, fn) return TimerScheduler.after(seconds, fn).armed == true end,
			})
		end
		if not privacy_owners.startup_checkpoint() then return end

	if menu_builder then
		-- Build the menu context once; shared between the initial menu build
		-- and the updater's on_available callback (which triggers a rebuild
		-- so the menu label changes when an update is found).
		local function _build_menu_ctx()
			-- Required here rather than at file scope: main() sits at LuaJIT's
			-- upvalue limit, and only the three log rows below use them.
			local LogOpeners = require("diagnostics.ui.log_openers")
			--- Hands one log path to xdg-open in the background.
			--- @param target string Absolute folder or file.
			--- @return boolean started
			local function xdg_open_log_target(target)
				Logger.info(LOG, "Opening %s", target)
				local started = os.execute(string.format("%s %s 2>/dev/null &", require("core.process.engine.system_commands").path("xdg-open"),
					require("core.text.engine.utils_core").shell_quote(target)))
				return started == true or started == 0
			end
			return {
				_version      = Version.VERSION,
				-- Read at every rebuild: the pause toggle rebuilds the menu, which
				-- grays the feature rows and turns the title row into « resume ».
				paused        = script_actions.is_paused(),
				is_paused     = script_actions.is_paused,
				on_toggle_pause = script_actions.toggle_pause,
				config        = hotstrings_config,
				engine        = engine,
				-- The dynamic-hotstrings manager, so its category can be a real row
				-- rather than the grayed "(no group loaded)" the manifest's
				-- hotstring_categories_dynamic used to resolve to: this driver's
				-- groups come from TOML file stems, and there is no dynamic TOML.
				dyn_hotstrings = dyn_hotstrings,
				-- The preview renderer's own copy of the four toggles, which a
				-- hotstrings scope refreshes alongside their canonical leaves.
				tooltip_preview = tooltip_preview,
				-- Layout > « Layout on pause / resume » lists and saves through it.
				pause_layout  = require("layouts.engine.emulation.pause_layout_switch"),
				layout        = opts.layout,
				log_level     = ScriptSettings.current(),
				-- Applied live rather than logged. The qwerty/azerty label describes
				-- the physical family used by heatmaps and finger metrics; text capture
				-- follows the active XKB state and never trusts this two-value label.
				--
				-- refresh() gives the same freshly dumped server keymap to stateful
				-- capture and to the inverse injection table, so hot system changes
				-- cannot update only one direction.
				on_layout_change = function(new_layout)
					local switch_started = require("core.logger.engine.perf_counters").trace("layout.switch")
					local refresh, set_layout, selected_keymap = keyboard_layout.refresh, keyboard_hook.set_layout, opts.keymap
					local function selected_map_current()
						return package.loaded["layouts.adapters.keyboard_layout"] == keyboard_layout
							and keyboard_layout.refresh == refresh and keyboard_hook.set_layout == set_layout
							and opts.keymap == selected_keymap
					end
					if not keyboard_hook.refresh_capture(new_layout, function()
						Logger.start(LOG, "Applying layout '%s'…", tostring(new_layout))
						return selected_map_current() and set_layout(new_layout) == true
							and selected_map_current() and refresh(selected_keymap) == true
					end, selected_map_current) then
						require("core.logger.engine.perf_counters").done("layout.switch", switch_started, "refused")
						Logger.error(LOG, "Layout '%s' refused — capture was not published.", tostring(new_layout))
						return
					end
					opts.layout = new_layout
					if webview_manager and webview_manager.set_daemon_state then
						-- The bridge owns more ports than the layout; retain its current
						-- callbacks without mutating any in-flight state's snapshot.
						local state = {}
						for key, value in pairs(webview_manager.get_daemon_state()) do state[key] = value end
						state.layout = new_layout
						webview_manager.set_daemon_state(state)
					end
					-- So the tick moves to the row the user just chose. Without it the
					-- menu still marks the old layout and the change reads as ignored.
					if rebuild_tray_menu then rebuild_tray_menu() end
					Logger.success(LOG, "Layout '%s' applied in %.0f ms.", tostring(new_layout),
						require("core.logger.engine.perf_counters").done("layout.switch", switch_started))
				end,
		keystats     = keystats,
		llm           = prediction_engine,
		gestures      = gestures,
		shortcuts     = shortcuts,
		tap_holds     = TapHold,
		updater       = updater,
		webview       = webview_manager,
			dry_run       = opts.dry_run,
			verbose       = opts.verbose,
			-- False when Quit is refused (a shutdown or reload owns the daemon, a global
			-- writer or a hotstring publication is pending): the tray tells the user.
			on_quit       = privacy_owners.tray_quit,
			-- Same code path the SIGHUP handler takes. The menu item used to
			-- shell out "kill -HUP $$", which signals the /bin/sh os.execute
			-- spawned — never this process — so Reload logged success and
			-- reloaded nothing.
			on_reload     = function() return perform_reload("the tray menu") end,
			reload_in_flight = privacy_owners.reload_in_flight,
			-- Opens one category's TOML in the user's editor. The category submenu
			-- offers it because a pack is a file people edit, and finding it by
			-- hand means knowing whether it came from the bundle or the user's own
			-- directory — which is exactly what the loader already resolved.
			-- Called by any menu row whose change the menu itself must reflect.
			-- Persisting here rather than in the shared catalogue keeps that module
			-- free of a storage dependency it has no other reason to carry.
			on_persist_terminators = terminator_settings.persist,
			on_menu_changed = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			-- A check asked from the tray: its answer is told, and the menu redrawn
			-- so an install row appears for a found release.
			on_update_checked = function(result)
				if notifier and ok_i18n and i18n_mod then
					local body = require("updater.engine.check_notice").body(result, i18n_mod.get, function(id)
						local channel = updater.CHANNELS.channel(id)
						return channel and i18n_mod.get(channel.label_key) or tostring(id)
					end)
					notifier.send(body, { title = i18n_mod.get("updater.window_title"),
						level = result.state == "error" and "warning" or "info" })
				end
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			-- An update downloaded and installed: the daemon restarts on it. Only an
			-- armed restart is announced as one; a refused one leaves the old daemon
			-- running and says so (UPD-09). Returns whether the restart was armed.
			on_update_finished = function(installed, tag, stage)
				local title = ok_i18n and i18n_mod and i18n_mod.get("updater.window_title") or nil
				if not installed then
					if notifier and title then
						notifier.send(i18n_mod.get(stage == "download" and "updater.install_error_download"
							or stage == "signature" and "updater.install_error_signature" or "updater.install_error"),
							{ title = title, level = "error" })
					end
					if rebuild_tray_menu then rebuild_tray_menu() end
					return false
				end
				local restarted = restart_on_installed_release(script_actions.is_paused()) == true
				if notifier and title then
					notifier.send(i18n_mod.get(restarted and "updater.installed_restarting" or "updater.installed_restart_refused")
						:gsub("{1}", (tostring(tag):gsub("%%", "%%%%"))), { title = title, level = restarted and "info" or "warning" })
				end
				return restarted
			end,
			-- Adding a delimiter needs a text field, and this driver's only text
			-- field is the settings window. Opening it is honest; a native prompt
			-- would mean a second dialog toolkit for one input.
			on_add_delimiter = function()
				if type(webview_manager) == "table" and type(webview_manager.show) == "function" then
					-- The directory name under common/ui/, which is what
					-- webkit_host.resolve_app_dir() looks for. It used to say
					-- "hotstrings_config": that name has a bridge in BRIDGE_MODULES but
					-- no page on disk, so the window opened and rendered
					-- "Error: app 'hotstrings_config' not found".
					webview_manager.show(require("settings.engine.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW)
				else
					Logger.warn(LOG, "No settings window available — a custom delimiter cannot be added.")
				end
			end,
			on_open_file = function(path)
				if type(path) ~= "string" or path == "" then return end
				Logger.info(LOG, "Opening hotstring file: %s", path)
				-- The shared quote closes, escapes and reopens an apostrophe: a pack
				-- under "/home/me/l'ergopti" once reached xdg-open as two broken
				-- words and silently opened nothing.
				os.execute(string.format("%s %s 2>/dev/null &", require("core.process.engine.system_commands").path("xdg-open"), require("core.text.engine.utils_core").shell_quote(path)))
			end,
			-- The three log rows open through ui/log_openers, shared with the
			-- gesture actions: every path comes from the sink that writes it, and
			-- a missing errors file is announced instead of opened blindly.
			on_open_logs = function()
				return LogOpeners.open_logs_folder(xdg_open_log_target)
			end,
			on_open_today_log = function()
				return LogOpeners.open_today_log(xdg_open_log_target)
			end,
			on_open_error_log = function()
				return LogOpeners.open_today_errors(xdg_open_log_target)
			end,
			-- The bridge opens its window: it replaces an open one and resets its mode
			on_healthcheck = function() require("diagnostics.ui.healthcheck.bridge").open() end,
			-- The composer check installs the shipped check composition, verifies it and
			-- removes it again; it reports in a dialog and in one evidence record
			on_composer_check = function() require("diagnostics.ui.field_check.composer_check").run() end,
			on_show_setup_wizard = function()
				if webview_manager then
					webview_manager.show("onboarding")
				else
					Logger.info(LOG, "[stub] Setup wizard — webview manager not available.")
				end
			end,
			on_set_log_level = function(lvl)
				if not ScriptSettings.set(lvl) then return false end
				Logger.info(LOG, "Log level set to %s.", lvl)
				if rebuild_tray_menu then rebuild_tray_menu() end
				return true
			end,
			-- The windows opened from now on read the choice (webkit_host.lua).
			on_set_reading_preference = function(owner, value)
				if not require(owner).set(value) then
					Logger.error(LOG, "Reading choice %s could not be saved; it is unchanged.", tostring(value))
					return false
				end
				Logger.info(LOG, "Reading choice set to %s.", tostring(value))
				if rebuild_tray_menu then rebuild_tray_menu() end
				return true
			end,
			on_toggle_confirm_quit = function()
				return require("core.lifecycle.engine.shutdown.quit_confirmation").toggle(rebuild_tray_menu)
			end,
			on_toggle_error_dialog = function()
				if not ErrorDialog then
					Logger.error(LOG, "The error window did not load; its setting cannot change.")
					return
				end
				if not ErrorDialog.set_enabled(not ErrorDialog.is_enabled()) then return end
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			}
		end

		-- Refresh callbacks only revoke RAM authority. GTK publication runs once
		-- after the keyboard pump, using the latest committed menu context.
		privacy_owners.menu_rebuild = (function(builder, tray, context)
			local build, publish, set_paused = builder.build, tray.setMenu, tray.setPaused
			return require("menu.ui.builder.rebuild_owner").new({
				current = function()
					return not shutdown.is_requested() and menu_builder == builder and tray_menu == tray
						and builder.build == build and tray.setMenu == publish and tray.setPaused == set_paused
				end,
				build = function()
					local ctx = context()
					return require("menu.ui.builder.timed_build").run(build, ctx), ctx.paused == true
				end,
				publish = publish,
				appearance = type(set_paused) == "function" and function(paused) return set_paused(paused) end or nil,
				on_error = function(reason) Logger.error(LOG, "Tray menu refresh refused: %s.", reason) end,
				carry_ref = require("menu.engine.manifest_menu").carry_row_ref,
			})
		end)(menu_builder, tray_menu, _build_menu_ctx)
		require("menu.ui.command").set_tree_source(privacy_owners.menu_rebuild.published_tree)
		rebuild_tray_menu = privacy_owners.menu_rebuild.request
		-- A preset edit or an automatic click changes the « Anti-veille » rows.
		require("shortcuts.engine.actions.auto_click").on_change(function() rebuild_tray_menu() end)
		-- Read ahead, in the background: a build no longer waits for bash and systemctl.
		require("onboarding.ui.menu_start_at_login").watch(function() rebuild_tray_menu() end)
		-- Drawn by the loop's first turn. Drawn here, before the keyboard is captured,
		-- the menu grayed every remap row and that turn built it all again.
		rebuild_tray_menu()

		if not privacy_owners.startup_checkpoint() then return end
		else
			-- The degraded tray, shown when the menu builder is unavailable.
			--
			-- The only two rows in this driver the shared renderer does not draw,
			-- and deliberately: they exist FOR the case where the menu subsystem
			-- failed to load, so routing them through it would make the fallback
			-- depend on the very thing it is there to survive without. Two rows,
			-- a name and a way out.
			--
			-- Their labels are still translated like every other one: this row
			-- carried the French word for « quit » written into the source, which is
			-- a label in one of the twenty-one languages this driver speaks.
			local quit_label = "Quitter"
			if ok_i18n and i18n_mod then
				quit_label = (i18n_mod.get("menu.global.quit"):gsub("^%S+%s+", ""))
			end
			tray_menu.setFallbackMenu("Ergopti " .. (opts.layout or "qwerty"), quit_label,
				function()
					-- The same user Quit owner as every other Quit (LCY-003). This
					-- row is the last way out of a daemon whose tray failed, so an
					-- owner that raises still ends the daemon, after saying so.
					local called, err = pcall(privacy_owners.user_quit, "degraded tray quit")
					if not called then
						Logger.error(LOG, "The user Quit owner raised (%s); quitting through the shutdown alone.", tostring(err))
						shutdown.request("degraded tray quit")
					end
				end)
		end
	elseif opts.tray and not tray_menu then
		Logger.warn(LOG, "Tray icon requested but the tray adapter could not load.")
	else
		-- Always state the tray decision: without this a launch that forgot --tray
		-- looks identical in the log to one where the adapter failed to load.
		Logger.info(LOG, "Tray icon disabled (no --tray) — running headless.")
	end
	BootProfiler.stage_done("tray", (opts.tray and tray_menu) and "tray loaded" or "headless")
	if not privacy_owners.startup_checkpoint() then return end

	BootProfiler.stage("services")

	-- 8.9b) Initialize the preview tooltip.
	--
	-- Fail-fast on the STYLE and soft on the renderer: a missing key in the
	-- shared constants is a broken install and must be loud, while an absent lgi
	-- is an ordinary machine that simply gets no preview.
	if tooltip_preview then
		local ok_style, style = pcall(function()
			return require("core.ui.ui.tooltip.config").load()
		end)
		if ok_style then
			tooltip_preview.init({
				style = style,
				config = hotstrings_config,
				on_render_failed = function()
					if rawequal(package.loaded["core.ui.ui.tooltip.preview"], tooltip_preview)
						and rawequal(package.loaded["core.ui.ui.tooltip.llm"], llm_overlay)
						and llm_overlay and type(llm_overlay.revoke_presentation) == "function" then
						llm_overlay.revoke_presentation()
					end
				end,
				on_expire = function()
					if prediction_engine and type(prediction_engine.on_hotstring_expired) == "function" then
						prediction_engine.on_hotstring_expired(engine:ai_context():text(), {
							app_id = _cached_app_id,
						})
					end
				end,
				-- A suggestion shown together with the preview stays, drawn alone.
				-- Deferred: a keystroke hides the preview, then dismisses the
				-- suggestion in the same turn.
				on_hidden = function()
					TimerScheduler.after(0, function()
						if rawequal(package.loaded["core.ui.ui.tooltip.preview"], tooltip_preview)
							and llm_overlay and type(llm_overlay.redraw_if_preview_hidden) == "function" then
							llm_overlay.redraw_if_preview_hidden()
						end
					end)
				end,
			})
			if not privacy_owners.startup_checkpoint() then return end
			-- Placed where the hotstring preview goes: without these the
			-- suggestions were centered on an assumed 1920x1080 screen.
			if llm_overlay and not llm_overlay.init({
				style = style,
				anchor_provider = tooltip_preview.resolve_anchor,
				screen_provider = tooltip_preview.screen_frame,
				-- llm.trigger.while_hotstring_tooltip = "both": one stack.
				companion = {
					rows = function()
						if not (prediction_engine and prediction_engine.shows_with_hotstring_rows()) then return nil end
						return tooltip_preview.showing_rows()
					end,
					showing = tooltip_preview.is_showing,
					prepare = tooltip_preview.retry_render_cleanup,
					ready = tooltip_preview.render_ready,
					revision = tooltip_preview.render_revision,
					covered = tooltip_preview.note_covered,
					redraw = tooltip_preview.redraw,
				},
				-- An offer left alone runs out, as on Windows and macOS.
				on_expire = function()
					if prediction_engine then prediction_engine.dismiss() end
				end,
				-- The Delays submenu's AI row overrides that lifetime, as on Windows
				-- and macOS.
				lifetime_override = function()
					local resolved = hotstrings_config.resolve(
						require("core.ui.ui.tooltip.config").llm_delay_category(), nil)
					if type(resolved) == "table" and resolved.has_override == true then return resolved.delay end
					return nil
				end,
			}) then llm_overlay = nil end
			Logger.info(LOG, "Preview tooltip initialized (renderer available: %s).",
				tostring(require("core.ui.adapters.graphics_renderer").is_available()))
		else
			Logger.error(LOG, "Tooltip style unreadable — no preview. %s", tostring(style))
			tooltip_preview = nil
			llm_overlay = nil
		end
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.9c) Apply the user's four preview toggles.
	--
	-- Until 2026-08-05 nothing did. preview.lua initializes its switch table to
	-- four `true`s at load and exposes set_enabled() to change them; no caller
	-- existed, so the manifest declared the four features for this driver, the
	-- renderer honored them on the hot path, and the values could never be
	-- anything but the load-time ones. The stored choice is pushed in once here
	-- and again on every menu change, rather than read inside M.show — that runs
	-- on the keystroke that might fire a hotstring, and a file read belongs
	-- nowhere near it.
	if tooltip_preview then
		PreviewSettings.init(function(name, value)
			tooltip_preview.set_enabled(name, value)
		end)
		if not privacy_owners.startup_checkpoint() then return end
		PreviewSettings.apply(tooltip_preview)
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.10b) Let a magic-key change actually reach the engine.
	--
	-- The scope publishes the preference only after both matchers accept it,
	-- retaining a refused inverse under the same ownership as other hotstrings.
	MagicKey.init(nil, function(new_char)
		local committed = require("hotstrings.engine.catalogue.scope").apply_magic(new_char, {
			config = hotstrings_config, preferences = require("hotstrings.engine.matcher.preferences"),
			dynamic = dyn_hotstrings, magic_key = MagicKey,
			reload = function() return reload_hotstrings("the magic key") end,
			after_restore = function()
				if rebuild_tray_menu then rebuild_tray_menu() end
				return true
			end,
		})
		if committed and rebuild_tray_menu then rebuild_tray_menu() end
		return committed == true
	end)

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.10b') Put the WPM widget back the way the user left it. Its visibility and
	-- color mode were not stored at all until now, so a user who turned it on
	-- found it gone after the next restart with the menu row unchecked — which
	-- reads as a control that does not work rather than one whose answer is not
	-- kept.
	if wpm_widget and type(wpm_widget.restore) == "function" then
		local ok_restore, err_restore = pcall(wpm_widget.restore)
		if not ok_restore then
			Logger.error(LOG, "WPM widget state could not be restored: %s.", tostring(err_restore))
		end
	end
	if not privacy_owners.startup_checkpoint() then return end
	-- The tray readout needs a tray: without --tray there is no panel item to sit beside.
	if wpm_tray_readout and opts.tray and tray_menu then
		local ok_restore, err_restore = pcall(wpm_tray_readout.restore)
		if not ok_restore then
			Logger.error(LOG, "WPM tray readout state could not be restored: %s.", tostring(err_restore))
		end
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.10c) Initialize the gestures manager (trackpad/mouse gesture recognition).
	if gestures then
		-- Required here, not at file scope: main() sits near LuaJIT's 60-upvalue limit.
		local ActionHandlers = require("shortcuts.engine.action_handlers")
		gestures.init({
			persist = true,
			action_handlers = ActionHandlers.compose(script_actions.handlers, shortcuts, prediction_engine),
			-- The text selected at the press starts a new hotstring.
			window_shortcuts = { hotstring_editor = require("hotstrings.ui.hotstring_editor.opening").open_from_shortcut },
			is_paused = function() return opts.dry_run or script_actions.is_paused() end,
		})
		Logger.info(LOG, "Gestures manager initialized.")
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.10d) Initialize the shortcuts manager (wrap symbols, CapsWord, text transforms).
	if shortcuts then
		shortcuts.init({ persist = true, capture_text_owner = secure_focus_guard.capture_text_owner })
		Logger.info(LOG, "Shortcuts manager initialized.")
		-- The named parts the personal file registers (Windows'
		-- RegisterPersonalFeature): their switches live in the manager's
		-- [shortcuts.personal], and a registration or a toggle redraws the tray.
		require("shortcuts.engine.personal_features").init({
			owner = "linux.daemon",
			saved = shortcuts.personal_switches,
			persist = shortcuts.set_personal_switch,
			category_on = shortcuts.is_enabled,
			default_for = require("menu.engine.manifest_reader").default_for,
			on_changed = function() if rebuild_tray_menu then rebuild_tray_menu() end end,
		})
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.10e) Wire daemon state into the webview manager so bridge handlers
	-- can query/control daemon modules (keystats, LLM, config, engine).
	if webview_manager then
		webview_manager.set_daemon_state({
			engine    = engine,
			keystats = keystats,
			config    = hotstrings_config,
			llm       = prediction_engine,
			gestures  = gestures,
			shortcuts = shortcuts,
			dyn_hotstrings = dyn_hotstrings,
			magic_key = MagicKey,
			input_capture_gate = input_capture_gate,
			is_paused = script_actions.is_paused,
			layout    = opts.layout,
			on_reload = function() return perform_reload("the paths editor") end,
			-- A layout install, update or removal changes the extension packs: the
			-- catalogue reloads in this process, so the layout manager window that
			-- asked stays open (layouts/ui/layout_manager/change.lua).
			reload_layout_extensions = function() return reload_hotstrings("the layout manager") == true end,
			on_config_changed = function()
				require("dictionary.engine.dictionary_layer").on_config_changed("a settings window")
				require("hotstrings.engine.dynamic.typography.typography_settings").refresh("a settings window")
				if rebuild_tray_menu then rebuild_tray_menu() end
			end,
			-- A release chosen in the Versions window is installed: the daemon
			-- restarts on it like after an update.
			restart_after_update = function() return restart_on_installed_release(script_actions.is_paused()) end,
			-- The setup wizard writes config.toml, which every module reads when
			-- it starts: the daemon restarts on it, as the other drivers reload.
			restart = function(reason) return restart_daemon(reason, script_actions.is_paused()) end,
			notify_restart_required = function()
				if notifier and ok_i18n and i18n_mod then
					notifier.send(i18n_mod.get("onboarding.done.restart_required"), {
						title = i18n_mod.get("onboarding.done.title"), level = "warning",
					})
				end
			end,
			-- A refusal may carry its own localized text (a value check naming the
			-- range), and a host may pass its own translator instead: the onboarding
			-- wizard speaks the language chosen on its first step.
			notify_error = function(key, detail)
				if notifier and ok_i18n and i18n_mod then
					local get = type(detail) == "function" and detail or i18n_mod.get
					local message = type(detail) == "string" and detail or get(key)
					notifier.send(message, {
						title = get("common.error_title"), level = "error",
					})
				end
			end,
		})
		Logger.info(LOG, "WebView manager daemon state wired.")
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- Completion belongs to the wizard's committed config, not to window creation.
	-- Run only after every bridge dependency is ready and never in hardware probes.
	require("onboarding.ui.startup").run({
		graphical = opts.tray == true and not opts.dry_run,
		path = require("settings.engine.paths").config("config.toml"),
		show = function(app) return webview_manager and webview_manager.show(app) == true end,
		fail = function(reason)
			Logger.error(LOG, "%s.", reason)
			if notifier and ok_i18n and i18n_mod then
				notifier.send(i18n_mod.get("onboarding.error.open_failed"), {
					title = i18n_mod.get("common.error_title"), level = "error",
				})
			end
		end,
	})
	-- The wizard's last answer: the import dialog it asked for before this restart.
	if webview_manager and opts.tray == true and not opts.dry_run then
		require("onboarding.engine.import_request").open_pending(require("core.fs.adapters.storage"),
			function() return require("hotstrings.ui.hotstring_editor.bridge").open_import(webview_manager) == true end,
			function()
				if notifier and ok_i18n and i18n_mod then
					notifier.send(i18n_mod.get("import.onboarding.open_failed"), {
						title = i18n_mod.get("common.error_title"), level = "error",
					})
				end
			end)
	end

	if not privacy_owners.startup_checkpoint() then return end
	if updater then
		local on_available = function(release)
			Logger.info(LOG, "Update available: %s — rebuilding menu.", release.tag)

			-- Told to the user, not only to the log. The other two drivers have
			-- notified here since the updater existed and the strings are already
			-- translated into all twenty-one locales; this driver wrote a log line
			-- nobody reads and left the news in the tray label.
			-- A release read from the public feed says it cannot be installed yet.
			local accepted = false
			if notifier and ok_i18n and i18n_mod then
				-- An installation that cannot replace itself (a package, a Flatpak, an
				-- AppImage in a folder the user cannot write) is told the page to
				-- download the new one from.
				local body = require("updater.engine.install_origin").release_notice(release,
					updater.installation_kind(), i18n_mod.get, updater.releases_page_url(),
					updater.installation_refusal())
				accepted = notifier.send(body, {
					title = i18n_mod.get("updater.tray_new_version_label"),
					level = "info",
				})
			end

			-- Rebuild the tray menu so the update label changes.
			if tray_menu and menu_builder then
				if rebuild_tray_menu then rebuild_tray_menu() end
			end
			return accepted == true
		end
		-- A paused driver dispatches no automatic check (the record is kept, so
		-- the check runs at the first evaluation after resuming).
		updater.init({ on_available = on_available, is_paused = script_actions.is_paused,
			on_checked = function() if rebuild_tray_menu then rebuild_tray_menu() end end })
	end
	-- The exchange rates of the day, when the user wants them.
	if not opts.dry_run then
		RuntimeGuard.call("daily rates", function()
			require("hotstrings.engine.expander.daily_rates").start({ is_paused = script_actions.is_paused })
		end)
	end
	-- What is copied from now on, encrypted on the disk. A failure costs the history
	-- alone, never the keyboard.
	if not opts.dry_run then
		RuntimeGuard.call("clipboard history start", function()
			require("clipboard.engine.history_owner").start({ foreground = function()
				-- Asked now: the polled window may be a quarter of a second old.
				local info = window_info and window_info.getFocused() or {}
				local app = info.appId ~= "" and info.appId or _cached_app_id
				return app, info.windowTitle or _polled_window.title
			end, paused = script_actions.is_paused,
				on_notice = function() if rebuild_tray_menu then rebuild_tray_menu() end end })
		end)
	end
	-- The user's programmable personal source runs last among the services,
	-- once everything it may require is initialized (Windows includes its
	-- personal .ahk, macOS runs its personal_shortcuts.lua, the same way).
	if not opts.dry_run then require("shortcuts.engine.personal_shortcuts").load() end
	BootProfiler.stage_done("services")
	if not privacy_owners.startup_checkpoint() then return end
	-- The snapshot, the watchers and the loop's setup, unattributed before.
	BootProfiler.stage("watchers")
	if not focus_watch_started or not privacy_owners.watch.wait_ready() then
		Logger.warn(LOG, "Native accessibility focus watcher unavailable; text automation and metrics stay closed.")
	end
	if secure_focus_guard.prime() then publish_admitted_focus() end

	-- Discover environment facts while the desktop still owns the keyboard.
	-- Only cached metadata formatting/logging may follow the ready announcement.
	do
		local prepared, emitter = pcall(DiagnosticSnapshot.prepare, { script_dir = SCRIPT_DIR })
		if prepared then privacy_owners.startup.snapshot = emitter
		else Logger.error(LOG, "Diagnostic snapshot could not be prepared: %s.", tostring(emitter)) end
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.11) Start file watchers (inotify-based TOML/.lua hot reload).
	-- Watches the hotstrings config directory and the project .lua files.
	-- When luv is available, uses native inotify; otherwise falls back
	-- to mtime polling driven by the event loop's onPeriodic callback.
	if file_watchers then
		-- A developer run (tools/dev/run-app/run-linux-dev.sh) also restarts on a saved
		-- .lua of the clone, as the macOS developer app reloads on one.
		local DevSource = require("core.lifecycle.engine.dev_source")
		file_watchers.start({
			hotstrings_dir = config_path,
			base_dir       = SCRIPT_DIR,
			personal_dir   = config_path,  -- personal TOMLs live alongside bundled ones
			on_reload      = function()
				Logger.info(LOG, "Config change detected — reloading hotstrings…")
				local reloaded = require("core.lifecycle.engine.reload.outcome").run(function() return hotstrings_config.reload() end)
				if reloaded and privacy_owners.menu_rebuild then privacy_owners.menu_rebuild.note_reload() end
			end,
			source_dirs      = DevSource.source_dirs(),
			on_source_change = DevSource.is_active() and function() perform_reload("a saved source file") end or nil,
		})
		Logger.info(LOG, "File watchers armed (%s).",
			file_watchers.has_inotify() and "inotify" or "mtime poll")
	end

	if not privacy_owners.startup_checkpoint() then return end
	-- 8.12) Start process lifecycle polling if the adapter loaded.
	-- tick() drives focus-change and app-launch/quit detection at 250 ms
	-- intervals; the event loop calls it periodically.
	-- The focused app_id upvalue is declared above (before on_char so both
	-- share it); the onFocusChange callback below keeps it current off the
	-- input path so on_char never spawns subprocesses on every keystroke.
	local tick_count = 0

	-- On GNOME and KDE Wayland the Shell extension and KWin script push focus
	-- changes to a resident worker; the poll then reads them from memory.
	if window_info and type(window_info.start_compositor_focus) == "function" then window_info.start_compositor_focus() end

	if process_lifecycle then
		-- « Touches de jeu »: a game's keys follow it from the first focus change.
		require("layouts.engine.game_keys_focus").start({
			-- The chat-mode indicator: a desktop notification that expires by itself.
			notify = function(text)
				if notifier then notifier.send(text, { level = "info" }) end
			end,
		})
		-- Game mode leaves the number row native too.
		keyboard_hook.set_number_row_native_gate(function() return require("layouts.engine.game_keys_focus").gaming() end)
		process_lifecycle.onFocusChange(function(appName, windowTitle, moved)
			keystats.discard_roi()
			wrap_on_type.end_selection_window()
			-- A focus change ends the typing burst: the speed widget hides (TWD-2).
			keystats.end_typing_burst()
			keystats.observe_hold_focus(appName)
			keystats.set_private_window(keystats.is_private_window(windowTitle))
			-- A focus change moves the caret to a different text context. The matcher
			-- and its aligned timing history must cross that boundary together.
			-- After another window the next run starts a word, as on Windows and macOS
			-- (invalidate_window_context): an unknown start made « arrute » of
			-- « arrête » typed after a window change. A title-only
			-- change of an admitted field keeps the word and the field verdict (a browser
			-- retitles while its address bar is typed in); the field's watch revokes it.
			local focus_effect = require("hotstrings.engine.word_reset").focus_change_effect({
				moved = moved == true, navigated = _navigation.last == true,
				protected = function() return keystats.is_context_protected(appName, windowTitle) end,
				admitted = function() return secure_focus_guard.text_automation() end,
			})
			local field_kept = focus_effect == "kept"
			_undoable = nil
			-- A kept field also keeps the preview and the prediction offered for it.
			if tooltip_preview and not field_kept then tooltip_preview.hide() end
			if llm_overlay and not field_kept then llm_overlay.hide() end
			if not field_kept then engine:reset(focus_effect == "word_start", nil, nil, "elsewhere") end
			_cached_app_id = (type(appName) == "string" and appName ~= "" and appName) or nil
			_polled_window.app, _polled_window.title = _cached_app_id, type(windowTitle) == "string" and windowTitle or nil
			require("layouts.engine.game_keys_focus").follow_focus(_cached_app_id)
			require("hotstrings.engine.catalogue.language_settings").follow_focus(_cached_app_id)
			if not field_kept then secure_focus_guard.window_changed() end
			-- Close the previous title using the existing transition policy. The
			-- privacy fence below retires the tentative new title until admission.
			keystats.set_window_title(_cached_app_id, windowTitle,
				math.floor(Monotonic.now_ms()))
			-- And the secure-field verdict, likewise. adapters/secure_field_detector
			-- was written, tested and never called: `refresh()` had no caller
			-- anywhere in the driver, so `isSecureField()` answered false forever and
			-- keystats.set_secure_field was a setter nothing set. The whole
			-- password-field filter — the reason the metrics manifest ships
			-- secure_filter_enabled at all — was inert, and it fails in the direction
			-- that records what it exists to suppress.
			--
			-- Here rather than per keystroke, deliberately: the probe spawns an AT-SPI
			-- query, and the focused element is what it can answer about.
			if not field_kept and secure_focus_guard.prime() then publish_admitted_focus() end
		end)
		-- start() seeds its change detector with the current window and therefore
		-- does not emit an initial callback. Prime the keystats explicitly so a
		-- dashboard opened before the first application switch has an owner for
		-- its foreground interval.
		local foreground = process_lifecycle.getForegroundApp()
		if not privacy_owners.startup_checkpoint() then return end
		_cached_app_id = foreground and foreground.appId ~= "" and foreground.appId or nil
		_polled_window.app = _cached_app_id
		require("layouts.engine.game_keys_focus").follow_focus(_cached_app_id)
		require("hotstrings.engine.catalogue.language_settings").follow_focus(_cached_app_id)
		_polled_window.title = foreground and foreground.windowTitle or nil
		keystats.observe_hold_focus(_cached_app_id)
		keystats.set_private_window(
			keystats.is_private_window(foreground and foreground.windowTitle))
		-- Primed here too. Without it the first window of the session — which on a
		-- login that restores a password manager is exactly the window that matters
		-- — is recorded until the user switches away from it.
		if secure_focus_guard.prime() then publish_admitted_focus() end
		if not privacy_owners.startup_checkpoint() then return end
		process_lifecycle.start()
	end

	-- 8.13) Event loop — luv native when available, pump fallback otherwise.
	-- The idle callback pumps the keyboard hook + tray menu;
	-- the periodic callback drives process_lifecycle.tick(),
	-- file_watchers.pump() (deadline check + mtime polling) and one batch of the
	-- at-rest migration.
	local function stop_input_loop()
		shutdown.request_failure("runtime callback failure", "runtime callback failure")
	end

	-- Summarizes the repeat streaks that are due, so a source that fell silent
	-- keeps no withheld count waiting for an unrelated line (logger SPEC § 4.2).
	local function flush_due_repeats() Logger.flush_repeats(false) end

	local file_watchers_retiring = false
	local on_periodic = function()
		if shutdown.is_requested() then shutdown.poll(); return end
		tick_count = tick_count + 1
		RuntimeGuard.call("logger repeat flush", flush_due_repeats)
		-- Here rather than in onIdle: it re-reads /proc/bus/input/devices, which
		-- has no business on the keystroke path. A keyboard unplugged and plugged
		-- back in gets a new eventN node, and restarting the remap daemon
		-- recreates the device this one prefers — neither announces itself on the
		-- descriptor already held.
		if not RuntimeGuard.call("keyboard device watchdog", keyboard_hook.check_device,
			stop_input_loop) then return end
		if process_lifecycle then
			local owner = process_lifecycle
			RuntimeGuard.call("process lifecycle tick", function() owner.tick(tick_count) end, function()
				if type(owner.stop) == "function" then owner.stop() end
				process_lifecycle = nil
			end)
		end
		-- Raw navigation invalidates synchronously. Dispatch/retry stays periodic
		-- after the shared focus-settle deadline; idle consumes retained results.
		-- Unknown and probe failure stay fail-closed.
		refresh_admitted_focus(false)
		RuntimeGuard.call("text automation notice", TextAutomationStatus.tick)
		if window_info and type(window_info.compositor_script_state) == "function" then
			RuntimeGuard.call("desktop focus notice", function()
				TextAutomationStatus.check_desktop_focus(window_info.compositor_script_state())
			end)
		end
		if window_info and type(window_info.compositor_extension_problem) == "function" then
			RuntimeGuard.call("desktop focus extension notice", function()
				TextAutomationStatus.check_focus_extension(window_info.compositor_extension_problem)
			end)
		end
		if file_watchers then
			local owner = file_watchers
			local function retire()
				if owner.stop() == true then
					file_watchers, file_watchers_retiring = nil, false
				end
			end
			if file_watchers_retiring then
				RuntimeGuard.call("file watcher retirement", retire)
			else
				RuntimeGuard.call("file watcher pump", owner.pump, function()
					-- Stop delivery once, retaining native debt for retries and shutdown.
					file_watchers_retiring = true
					retire()
				end)
			end
		end
		-- One bounded batch per tick, and only while a migration is in flight.
		-- Deliberately NOT on the idle callback: that one runs between keystrokes,
		-- and a batch costs one openssl spawn per value.
		RuntimeGuard.call("keystats migration pump", keystats.pump_migration)
		-- Off the input path: the tap-to-click setting of a pad in use, when due.
		RuntimeGuard.call("tap-to-click setting refresh", keystats.refresh_tap_settings)
		-- The per-device ledger follows the committed store one bounded slice
		-- at a time, so the other drivers can import this device's metrics.
		RuntimeGuard.call("keystats ledger pump", keystats.pump_ledger)
		-- A shortcut owner whose config.toml read failed reads it again here,
		-- when due and while the keyboard is quiet, never on a key.
		RuntimeGuard.call("shortcut configuration retry", function()
			for _, name in ipairs({ "shortcuts.engine.tap_keys", "shortcuts.engine.script_chords",
				"shortcuts.engine.keyboard_shortcuts" }) do
				local owner = package.loaded[name]
				if type(owner) == "table" then owner.retry_failed_load() end
			end
		end)

		-- Persist. Until now the ONLY two flush() call sites were the SIGTERM
		-- handler and the clean exit after the loop returns — so a SIGKILL, an OOM
		-- kill, a power loss or an X crash discarded the entire session's metrics,
		-- and a session spanning midnight was stamped end to end with the shutdown
		-- date because both the date and the timestamp are computed at flush time.
		--
		-- The cadence is the cross-driver one: common/modules/timings/constants
		-- .toml [keystats] ingest_tick_ms, which Windows already uses as its
		-- INGEST_TICK_MS and macOS as INGEST_TICK_SEC. Counted in ticks rather than
		-- measured against a clock, because the periodic callback's own period is
		-- the only interval this loop can be sure of.
		if tick_count % FLUSH_EVERY_TICKS == 0 then
			RuntimeGuard.call("keystats periodic flush", keystats.flush_periodic)
		end

		-- The machine's own state. The sampler decides for itself whether enough
		-- time has passed, so calling it every tick costs a comparison — putting
		-- the interval here as well would be a second place to change it.
		-- A paused driver counts no system day state either (EDD-1).
		if system_metrics and not script_actions.is_paused() then
			local owner = system_metrics
			RuntimeGuard.call("system metrics sampler", function()
				owner.tick(function() return not script_actions.is_paused() end)
				-- A desktop change is an instant, not a state: it is read on every
				-- tick, where a sample interval would miss most of them.
				owner.observe_desktop()
			end, function() system_metrics = nil end)
		end
		-- Internet and VPN transitions, the Windows events_network rows. The
		-- module owns its sampler (this loop is at LuaJIT's upvalue limit) and
		-- decides which probe is due; reachability answers later through libuv.
		RuntimeGuard.call("network metrics sampler", function()
			require("metrics.engine.system.network_metrics").daemon_tick(keystats.record_network_event, keystats.is_collecting())
		end)
		-- Window moves, resizes and monitor changes (X11, in process) and the
		-- capture-program presence (procfs); the module paces both readings.
		RuntimeGuard.call("topology metrics sampler", function()
			require("metrics.engine.system.topology_metrics").daemon_tick(keystats.record_topology_event)
		end)

		-- The WPM readouts' clock: the floating widget and the tray readout each
		-- redraw at their shared rate however often this runs, from the live
		-- stats — the speed of the text reaching the page, and its source.
		if wpm_widget or wpm_tray_readout then
			local now_ms = Monotonic.now_ms()
			local live = keystats.get_live_stats(now_ms)
			-- A paused script shows no speed, as on Windows and macOS.
			local paused = script_actions.is_paused() == true
			if wpm_widget then
				local owner = wpm_widget
				RuntimeGuard.call("WPM widget tick", function()
					owner.tick(live, now_ms / 1000, paused)
				end, function()
					if type(owner.stop) == "function" then owner.stop() end
					wpm_widget = nil
				end)
			end
			if wpm_tray_readout then
				local owner = wpm_tray_readout
				RuntimeGuard.call("WPM tray readout tick", function()
					owner.tick(live, now_ms / 1000, paused)
				end, function()
					wpm_tray_readout = nil
				end)
			end
		end
	end

	if not privacy_owners.startup_checkpoint() then return end
	CrashReporter.remove_legacy_dumps()
	if not privacy_owners.startup_checkpoint() then return end
	-- UI preparation can outlive an XKB change; resolve again before grabbing,
	-- unless the desktop source proves the published layout still current.
	if not keyboard_layout.refresh_unless_current(opts.keymap) then
		Logger.error(LOG, "Layout unresolved before the grab — XKB capture cannot start, so the daemon stops.")
		-- keyboard_hook.start refuses without XKB capture, so this start ends
		-- below; the notice says so instead of promising a degraded mode, and
		-- the unit's start limit bounds the retries (component_status).
		local layout_i18n = RuntimeGuard.optional_require("core.i18n.engine.i18n")
		if layout_i18n then
			local function say(key) local ok, value = pcall(layout_i18n.get, key) return ok and value or key end
			local report_label = (say("menu.debug.report_bug"):gsub("^[^%w]*%s+", ""))
			local reported = require("core.ui.engine.component_status").report({
				code = "layout_unresolved",
				title = say("startup.linux_layout_unresolved_label"),
				body = (say("startup.linux_layout_unresolved_body"):gsub("{1}", function() return report_label end)),
				active = function() return not keyboard_layout.is_ready() end,
			}, { notifier = require("platform.system.notifier") })
			-- The tray was built before this check: its problem row needs a redraw.
			if reported and rebuild_tray_menu then rebuild_tray_menu() end
		end
	end
	BootProfiler.stage_done("watchers")
	if not privacy_owners.startup_checkpoint() then return end
	-- Retain the selected inverse publisher before any source-acquisition callback.
	local capture_layout = keyboard_layout
	local capture_publish, capture_ready = keyboard_layout.publish_current_capture, keyboard_layout.is_ready
	local capture_override = opts.keymap
	local function publish_reacquired_capture()
		local function current()
			return package.loaded["layouts.adapters.keyboard_layout"] == capture_layout
				and capture_layout.publish_current_capture == capture_publish
				and capture_layout.is_ready == capture_ready and opts.keymap == capture_override
		end
		if not current() or type(capture_publish) ~= "function" or type(capture_ready) ~= "function" then return false end
		if capture_publish(capture_override) ~= true or not current() then return false end
		return capture_ready() == true and current()
	end

	BootProfiler.stage("input hooks")
	if not privacy_owners.startup_checkpoint() then return end
	-- The typing path reads these sources once, on first use. Read here, they
	-- keep two config.toml decodes and two JSON catalogues out of the first
	-- keystroke, which an X270 logged as an 89 ms input.dispatch. Each owner
	-- logs its own refusal; an unread tap-key list is read again by its key.
	require("hotstrings.engine.word_reset").current()
	RepeatKey.is_enabled()
	keystats.load_media_policy()
	local tap_keys_read, tap_keys_error = pcall(tap_keys.keys)
	if not tap_keys_read then
		Logger.error(LOG, "The tap-key list could not be read before the first key: %s.", tostring(tap_keys_error))
	end
	if event_loop.run ~= privacy_owners.startup.await_retirement then error("Startup event-loop ownership changed", 0) end
	-- Kept: the hook supervisor starts the hook again with these same options.
	local hook_start_options = {
		onCaptureReacquired = publish_reacquired_capture,
		device = device,
		pinned = opts.device ~= nil,
		layout = opts.layout,
		intercept  = opts.grab,
		onChar  = on_char,
		onKey   = on_control,
		onClick = on_click,
		onPointerEvent = on_pointer_event,
		onPhysical = on_physical,
		onConsume = on_consume,
		-- Caps Lock and AltGr holding a custom modifier of the emulated layout
		-- (Neo's Mod3 and Mod4) are its plain keys. Required inline: main() sits
		-- at LuaJIT's upvalue limit.
		onHeldModifierKey = function(detail)
			return require("layouts.engine.registry.emulation").on_held_modifier_key(detail)
		end,
		onDesync = function()
			_undoable = nil
			_last_offered = nil
			if tooltip_preview then tooltip_preview.hide() end
			if prediction_engine then prediction_engine.cancel() end
			-- Lost input means the text around the caret is a guess.
			engine:reset(false, nil, nil, "gone")
		end,
		-- How long each key was held. The release is seen only inside the hook,
		-- which is why the measurement lives there and the accounting here.
		onHold = on_hold,
		onHoldAdmission = hold_admission,
		onEmitRaw  = injector.emit_key,
		-- A mouse the navigation layer holds for its wheel bindings moves on through it.
		onEmitRelative = injector.emit_relative,
		onReleasePointer = injector.release_pointer,
		outputBroker = injector.output_broker(),
		requireOutputBroker = opts.grab == true,
	}
	keyboard_hook.start(hook_start_options)
	if not privacy_owners.startup_checkpoint() then return end
	Logger.info(LOG, "Keyboard hook started in %s mode.",
		opts.grab and "INTERCEPT (device grabbed)" or "OBSERVE (--no-grab)")
	if not privacy_owners.startup_checkpoint() then return end

	if not keyboard_hook.isRunning() then
		Logger.error(LOG, "Keyboard hook failed to start — exiting.")
		print("Error: could not start the keyboard hook.")
		error("Keyboard hook startup refused", 0)
	end
	-- A hook that stops on its own (a retired capture, an output failure) is
	-- started again, with the output channel it forwards through, instead of
	-- ending the daemon (platform/input/hook_supervisor.lua).
	privacy_owners.hook_supervisor = require("platform.input.hook_supervisor").new({
		hook = keyboard_hook, now_ms = Monotonic.now_ms,
		restart = require("platform.input.hook_restart").of({
			hook = keyboard_hook, start_options = hook_start_options, publish = publish_reacquired_capture,
			reopen_output = opts.grab and function() return injector.reopen_fast_channel() end or nil,
			output_broker = function() return injector.output_broker() end,
		}),
	})
	-- start() recreates capture and seeds CapsLock from the acquired keyboard.
	-- Publish the selected inverse on that exact state before any input is pumped.
	do
		local await_retirement = event_loop.run
		local publication, ready, running = keyboard_layout.publish_current_capture,
			keyboard_layout.is_ready, keyboard_hook.isRunning
		local ok, published = pcall(function()
			return type(publication) == "function" and publication(opts.keymap) == true
				and running() == true and ready() == true
		end)
		if not ok or published ~= true or keyboard_layout.publish_current_capture ~= publication
			or keyboard_layout.is_ready ~= ready or keyboard_hook.isRunning ~= running
			or event_loop.run ~= await_retirement
			or running() ~= true then
			error("Current capture inverse publication refused at startup", 0)
		end
	end
	if not privacy_owners.startup_checkpoint() then return end
	BootProfiler.stage_done("input hooks", string.format("mode %s, layout %s",
		tostring(keyboard_hook.get_mode and keyboard_hook.get_mode() or "unknown"),
		keyboard_layout.is_ready() and "resolved" or "unresolved"))

	-- Tap-holds rewrite the grabbed stream, so they need the grab: without it the
	-- physical key already reached the desktop and there is nothing to rewrite.
	Logger.info(LOG, "Tap-holds: %s.", not TapHold.feature_enabled() and "off" or not TapHold.is_active() and "inactive"
		or (keyboard_hook.get_mode and keyboard_hook.get_mode() == "intercept") and "active"
		or "configured, but inert without the keyboard grab (--no-grab)")

	-- Each character the text callback keeps from the engines is told as it
	-- happens (debug), not only in the shutdown summary.
	require("metrics.engine.typed_input_withheld").set_observer(function(reason, error_type)
		Logger.debug(LOG, "Typed input withheld from the engines: %s%s.", reason,
			error_type and (" (prediction error type " .. error_type .. ")") or "")
	end)
	Logger.success(LOG, "Daemon ready (device=%s input_family=%s layout=\"%s\" mappings=%d dry_run=%s tray=%s).",
		device, opts.layout, keyboard_layout.layout_name() or "unresolved", mapping_count, tostring(opts.dry_run), tostring(opts.tray and tray_menu ~= nil))
	if not privacy_owners.startup_checkpoint() then return end
	local boot_ms = BootProfiler.complete()
	-- An update watcher that started this daemon keeps it only once it reports ready.
	require("updater.engine.boot_ready").report("daemon ready")
	-- The Reload this boot completes, if any, from its request in the previous daemon.
	local reload_ms = require("core.timing.engine.reload_timing").complete()
	if not privacy_owners.startup_checkpoint() then return end
	emit_diagnostic_snapshot(boot_ms, opts, ok_i18n and i18n_mod or nil, privacy_owners.startup.snapshot)
	privacy_owners.startup.snapshot = nil
	-- Optional: a control that cannot start is logged and the daemon runs on.
	privacy_owners.driver_control = require("core.lifecycle.engine.driver_control").start({
		pid = require("luv").os_getpid(), reload = perform_reload,
		boot_outcome = function()
			if boot_catalogue_complete then return true end
			return false, "refused"
		end })
	if not privacy_owners.startup_checkpoint() then return end
	-- Optional too: the field report collector's no-click checks (diagnostics/engine/field_run/field_run.lua).
	-- A timed reload step resumes here, in the successor, with the reload just measured.
	privacy_owners.field_run = require("diagnostics.engine.field_run.field_run").start({ pid = require("luv").os_getpid(),
		reload = perform_reload, reload_ms = reload_ms })
	-- An in-app field report the previous daemon died under is told now, with
	-- the step it stopped at and its partial report's folder.
	do
		local told, told_error = pcall(function()
			return require("diagnostics.ui.field_check.field_report").show_interrupted_run()
		end)
		if not told then
			Logger.error(LOG, "The interrupted field report notice failed: %s.", tostring(told_error))
		end
	end
	if not privacy_owners.startup_checkpoint() then return end
	privacy_owners.finish_startup()
	if not privacy_owners.startup_checkpoint() then return end
	if event_loop.run ~= privacy_owners.startup.await_retirement then error("Startup event-loop ownership changed", 0) end
	event_loop.defer(function() require("shortcuts.engine.keyboard_shortcuts").load_ahead() end)
	-- The first preview's fonts and window, before the user is in a word.
	if tooltip_preview then
		event_loop.defer(function() RuntimeGuard.call("preview prewarm", tooltip_preview.prewarm) end)
	end
	event_loop.defer(function()
		RuntimeGuard.call("configuration folder volume check", function()
			require("settings.engine.folder_volume").check_at_start(notifier)
		end)
	end)
	-- Typography reads its rules after « ready », only when its switch is on.
	event_loop.defer(function() require("hotstrings.engine.dynamic.typography.typography_settings").start_or_report() end)
	-- The dictionary layer starts after « ready » and reads its dictionaries on a
	-- later turn of its own, only when a switch is on: the boot never waits for
	-- them ({ergoptia.docs}/design/dictionary-autocorrect.md). A refusal leaves it off.
	require("dictionary.engine.daemon_start").start({
		engine = engine, defer = event_loop.defer, overlay = llm_overlay, prediction = prediction_engine,
		focus_guard = secure_focus_guard, dry_run = opts.dry_run == true, injector = injector, keystats = keystats,
		dyn_hotstrings = dyn_hotstrings, app_id = function() return _cached_app_id end, refresh_menu = rebuild_tray_menu,
		learnable = function() return _metrics_admitted end,
		preview_showing = function() return tooltip_preview ~= nil and tooltip_preview.is_offered() == true end,
	})

	-- The result of a sum (hotstrings.typed_sums), offered in the overlay of the predictions.
	require("hotstrings.engine.expander.typed_sum").start({
		engine = engine, overlay = llm_overlay, prediction = prediction_engine, dry_run = opts.dry_run == true,
		blocks_text = function() return secure_focus_guard.blocks_text() == true end,
		capture_text_owner = function() return secure_focus_guard.capture_text_owner() end,
		inject = function(erase, text, destination) return injector.inject(erase, text, false, nil, destination) end,
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		preview_showing = function() return tooltip_preview ~= nil and tooltip_preview.is_offered() == true end,
		undo = function(edit, destination, buffer, boundary)
			_undoable = require("hotstrings.engine.expander.undo_record").of(edit, {
				restores = WordReset.backspace_restore_enabled(), buffer = buffer, boundary = boundary,
				destination = destination, committed_ms = Monotonic.now_ms(),
			})
		end,
	})
	require("hotstrings.engine.expander.reminder").start({ engine = engine, defer = event_loop.defer, caret_steps = injector.caret_steps, notifier = notifier })

	-- The idle wait's companions, refilled on every wait: one array, so a wait
	-- allocates nothing.
	local idle_companions = {}
	event_loop.run({
		onIdle = function()
			if shutdown.is_requested() then shutdown.poll(); return end
			local hook_down = not keyboard_hook.isRunning() and not keyboard_hook.isRecovering()
			if hook_down then
				-- A stop nobody asked for is restarted; only a spent restart budget
				-- keeps the run-time failure exit a service manager can act on. A
				-- deliberate stop belongs to the shutdown coordinator, so one seen
				-- here without a requested shutdown is an ownership fault.
				local state = privacy_owners.hook_supervisor.poll()
				if state == "exhausted" or state == "stopped" then
					shutdown.request_failure("keyboard hook stopped")
					return
				end
			end
			-- A capture that stops or comes back grays or restores the remap features.
			require("tap_hold.ui.remap_capability").poll(rebuild_tray_menu)
			-- The tray keeps running while a restart waits, so Quit still answers.
			if tray_menu then
				local owner = tray_menu
				RuntimeGuard.call("tray pump", owner.pump, function()
					if type(owner.destroy) == "function" then owner.destroy() end
					tray_menu = nil
				end)
			end
			-- The floating WPM widget owns its window's event delivery; it must not
			-- depend on the tray having been started.
			local wpm_surface = require("metrics.adapters.wpm_surface")
			RuntimeGuard.call("WPM surface pump", wpm_surface.pump)
			privacy_owners.watch.pump()
			RuntimeGuard.call("metrics SQLite flush acknowledgment", keystats.pump_flush)
			-- Consume owned results promptly; fresh dispatch/retry stays periodic.
			if secure_focus_guard.has_context_operation() then refresh_admitted_focus(false) end
			if hook_down then return end
			if not RuntimeGuard.call("keyboard pump", keyboard_hook.pump, stop_input_loop) then return end
			-- The touchpad, on the same tick as the keyboard. Cheap when nothing is
			-- reading: gestures.pump() returns 0 immediately unless start_reading()
			-- found a device and opened it, so a machine without a touchpad pays a
			-- function call per tick and nothing else.
			--
			-- A failed pump stops the READER and nothing else. The same module is
			-- the action catalogue every tap-hold, keyboard shortcut and tray row
			-- runs its actions through; dropping the handle here used to turn one
			-- touchpad error into dead tap actions until a restart.
			if gestures and type(gestures.pump) == "function" then
				local owner = gestures
				RuntimeGuard.call("gesture pump", owner.pump, owner.stop_reading)
			end
			-- After the keys of this tick: a visible tooltip follows the caret.
			if privacy_owners.watch.take_caret_move() then
				RuntimeGuard.call("tooltip caret follow", require("core.ui.ui.tooltip.preview").follow_caret)
			end
			if privacy_owners.menu_rebuild then
				local owner = privacy_owners.menu_rebuild
				RuntimeGuard.call("tray menu rebuild", owner.pump, owner.stop)
			end
			-- Without the tray no GTK descriptor is polled: a widget on screen
			-- is dragged and redrawn by these ticks alone.
			return tray_menu == nil and wpm_surface.is_visible()
		end,
		onPeriodic = on_periodic,
		periodSec = 0.25,
		-- Sleep on the input descriptors between ticks instead of spinning a core,
		-- on the loop's libuv descriptor, so a socket, pipe or file write
		-- acknowledgment wakes it, and on the tray's GLib descriptors, so a
		-- panel's request does too.
		idleWait = function(timeout_ms, loop_companion)
			local count = 0
			if loop_companion then count = count + 1; idle_companions[count] = loop_companion end
			local tray_companion = tray_menu and tray_menu.wait_companion() or nil
			if tray_companion then count = count + 1; idle_companions[count] = tray_companion end
			for index = count + 1, #idle_companions do idle_companions[index] = nil end
			return keyboard_hook.idle_wait(timeout_ms, idle_companions)
		end,
	})

	-- 8.14) Clean exit.
	-- Also covers an event-loop backend that returned on its own: every owner is
	-- quiesced before any final resource is destroyed, and duplicate requests are
	-- harmless.
	shutdown.request("event loop returned")
	if shutdown.is_pending() then error("Native shutdown cleanup remains unacknowledged after event-loop return", 0) end
	if llm_overlay then llm_overlay.hide() end
	if injector.close_fast_channel() ~= true then error("Final output retirement remains unacknowledged", 0) end
	if file_watchers then file_watchers.stop() end
	if process_lifecycle then process_lifecycle.stop() end
	if tray_menu then tray_menu.destroy() end

	local stats = keystats.get_session_stats()
	Logger.info(LOG, "Session ended: %d keystroke(s), ~%d word(s), %ds.",
		stats.keystrokes, stats.words, math.floor(stats.duration_ms / 1000))
	-- What the text callback kept from the engines this session, by reason.
	Logger.info(LOG, "%s", require("metrics.engine.typed_input_withheld").summary())
	require("metrics.engine.typed_input_withheld").set_observer(nil)
	-- Metrics persistence was acknowledged by the shutdown coordinator.
	-- The last chance to emit the withheld counts of every open streak.
	-- The interval since the last summary, which a short session never reached.
	require("core.logger.engine.perf_counters").flush_now()
	Logger.flush_repeats(true)
	Logger.info(LOG, "Daemon exiting.")
end

-- The daemon runs under the crash reporter, which until now had no caller at
-- all: diagnostics/engine/reports/crash_reporter.lua was written, tested, and reachable
-- only from its own test file. A driver that runs for weeks in the background
-- and dies at 3 a.m. leaves the user with a tray icon that is simply gone and
-- nothing on disk saying why — the log's last line is whatever it was doing, not
-- what killed it.
--
-- protect() rather than a bare xpcall here, so the traceback, the log line and
-- the crash file all come from one place. It captures the stack inside the
-- message handler, before the unwind.
local ok_main, err_main = pcall(function()
	local ok, result = CrashReporter.protect("ergopti_hotstrings", main)
	if not ok then error(result, 0) end
end)
if not ok_main then
	-- Withheld counts first, so the fatal line stays the last thing in the log.
	-- Guarded because the crash may have come from the logger itself, and
	-- nothing may stand between an unhandled error and the non-zero exit below.
	local flushed, flush_err = pcall(Logger.flush_repeats, true)
	if not flushed then
		pcall(io.stderr.write, io.stderr, "[ergopti_hotstrings] terminal log flush failed: " .. tostring(flush_err) .. "\n")
	end
	pcall(Logger.error, LOG, "Daemon terminated by an unhandled error: %s", tostring(err_main))
	-- The protected Main/native frames have unwound, so a late constructor can
	-- no longer publish an owner after this transaction has acknowledged it.
	if privacy_owners.startup then privacy_owners.finish_startup("startup runtime failure") end
	-- Non-zero, so systemd sees a failure and its Restart= policy applies. A daemon
	-- that crashes and exits 0 is a daemon the supervisor believes finished its work.
	-- A refused start keeps the status its refusal chose (RestartPreventExitStatus).
	os.exit(startup_refusal_status or 1)
end
-- Input that stopped at run time is a failure for the supervisor too (LCY-001);
-- the teardown above already ran, so only the status remains to report.
if shutdown.failure() then
	pcall(Logger.error, LOG, "Daemon exiting after a run-time failure: %s.", shutdown.failure())
	os.exit(ShutdownCoordinator.RUNTIME_FAILURE_EXIT_CODE)
end
