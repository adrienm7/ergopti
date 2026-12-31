--- tests/support/main_startup_fixture.lua
--- ==============================================================================
--- MODULE: Actual Main Startup Sequence Fixture
--- DESCRIPTION:
--- Executes the production startup tail in its original source order. Explicit
--- UI, native input and loop ports observe acquisition; no kernel is acquired.
--- ==============================================================================
local M = {}
local helpers = require("tests.helpers")
local Coordinator = require("core.lifecycle.engine.shutdown.coordinator")
local Gate = require("platform.input.capture_gate")
local Onboarding = require("onboarding.ui.startup")
local ImportRequest = require("onboarding.engine.import_request")
local WidgetsRequest = require("onboarding.engine.widgets_request")

--- Runs actual Main startup statements through its first real idle callback.
--- @param options table|nil Controlled refusal and synchronous native callback.
--- @return table observed Exact boundary observations and protected result.
function M.run(options)
	options = options or {}
	local file = assert(io.open(os.getenv("ERGOPTI_STARTUP_SOURCE") or helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
	local source = file:read("*a"); file:close()
	local first = assert(source:find("\t-- 8.8) Start the keyboard hook adapter", 1, true))
	local last = assert(source:find("\nend\n\n-- The daemon runs under the crash reporter", first, true))
	local installer = assert(source:match("(local function install_signal_handlers%(%).-)%s*%-%- ========================================="))
	local terminal = assert(source:find('local ok_main, err_main =', last, true))
	local observed = { events = {}, grabbed = false, opens = 0, closes = 0, pumps = 0,
		loops = 0, loop_stops = 0, service_stops = 0, callbacks = {}, services = false,
		preparing = false, ui_entered = false, ui_returned = false, signals_active = false, signal_stops = 0,
		application_loops = 0, owner_after_request = false, automation = 0, loop_after_complete = false,
		foreign_loops = 0, layout_refreshes = 0, warnings = {} }
	local env = setmetatable({}, { __index = _G })
	local function record(name) observed.events[#observed.events + 1] = name end
	local function native_callback(boundary)
		if options.on_boundary then options.on_boundary(boundary, observed, env) end
	end
	local function finish_acquisition(boundary)
		if env.shutdown.is_requested() then observed.owner_after_request = true end
		if options.throw_at == boundary then
			observed.preparing = false
			error("controlled acquisition failure at " .. boundary, 0)
		end
		observed.preparing = false
	end
	local function ui(boundary)
		observed.ui_entered, observed.preparing = true, true
		record(boundary)
		native_callback(boundary)
		if options.block == boundary then coroutine.yield("controlled preparation remains blocked") end
		if env.shutdown.is_requested() then observed.acquired_after_request = true end
		observed.services = true
		finish_acquisition(boundary)
		observed.ui_returned = true
		record(boundary .. ".returned")
	end
	local hook = {
		start = function(hook_options)
			observed.hook_options = hook_options
			observed.preparing = true
			record("hook.start"); native_callback("hook.start")
			if options.hook_refused then observed.preparing = false; return false end
			observed.grabbed = true; finish_acquisition("hook.start"); return true
		end,
		isRunning = function() return observed.grabbed end,
		isRecovering = function() return false end,
		stop = function()
			record("hook.stop"); observed.grabbed = false
			observed.hook_stop = { deliberate = true, reason = "owner_stop", detail = "stopped by its owner" }; return true
		end,
		emergency_stop = function(reason)
			record("hook.emergency"); observed.grabbed = false
			observed.hook_stop = { deliberate = false, reason = "emergency_stop", detail = tostring(reason) }; return true
		end,
		-- The daemon's hook supervisor tells a quit from a failure by this.
		last_stop = function() return observed.hook_stop end,
		get_mode = function() return observed.grabbed and "intercept" or "observe" end,
		pump = function()
			record("hook.pump"); observed.pumps = observed.pumps + 1
			observed.pump_blocked = env.input_capture_gate.blocks_text()
			observed.pump_services = observed.services
			if observed.pump_blocked then observed.hook_options.onConsume({}) end
		end,
	}
	local loop = {
		run = function(callbacks)
			record("loop.run"); observed.loops = observed.loops + 1
			if callbacks.onIdle ~= env.shutdown.poll then observed.application_loops = observed.application_loops + 1 end
			if options.loop_throws then error("controlled event loop admission failure", 0) end
			observed.loop_after_complete = observed.loop_after_complete
				or (env.shutdown.is_requested() and not env.shutdown.is_pending())
			callbacks.onIdle()
			if env.shutdown.is_pending() then env.shutdown.poll() end
		end,
		stop = function() record("loop.stop"); observed.loop_stops = observed.loop_stops + 1 end,
		defer = function() return true end,
	}
	local function compile(body)
		if setfenv then return setfenv(assert(loadstring(body, "actual Main startup sequence")), env) end
		return assert(load(body, "actual Main startup sequence", "t", env))
	end
	local noop = function() end
	-- The worker was started above this slice; its first answer is read inside it.
	env.focus_watch_started = true
	env.privacy_owners = { watch = { pump = noop, take_caret_move = function() return false end,
		wait_ready = function() record("focus.ready"); return options.focus_unready ~= true end } }
	env.shutdown = Coordinator.new({
		pre_wait = { { name = "prepared services", wait_for_ack = true, stop = function()
			record("services.stop")
			observed.service_stops = observed.service_stops + 1
			if observed.preparing then observed.cleanup_inside_preparation = true; return false end
			if options.async_service and observed.service_stops == 1 then return false end
			observed.services = false; return true
		end } },
		final_wait = compile("return " .. assert(source:match("final_wait%s*=%s*(%b{})")))(),
		keyboard_hook = hook, event_loop = loop,
	})
	env.input_capture_gate = Gate.new()
	observed.capture_gate = env.input_capture_gate
	observed.coordinator = env.shutdown
	env.keyboard_hook, env.event_loop = hook, loop
	env.injector = {
		open_fast_channel = function()
			observed.preparing = true
			observed.opens = observed.opens + 1; record("output.open"); native_callback("output.open")
			finish_acquisition("output.open"); return not options.fast_refused
		end,
		close_fast_channel = function() observed.closes = observed.closes + 1; record("output.close"); return true end,
		output_broker = function() return {} end,
		emit_key = noop,
	}
	local function layout_refresh()
		observed.layout_refreshes = observed.layout_refreshes + 1
		record("layout.refresh"); native_callback("layout.refresh"); return true
	end
	env.keyboard_layout = {
		refresh = layout_refresh,
		-- The pre-grab resolve: the same boundary, proven or dumped again.
		refresh_unless_current = layout_refresh,
		is_ready = function() return true end,
		-- The Daemon ready line names the layout the session loaded.
		layout_name = function() return "Controlled (US)" end,
		publish_current_capture = function()
			observed.preparing = true
			record("layout.publish"); native_callback("layout.publish")
			finish_acquisition("layout.publish")
			return not options.layout_refused
		end,
	}
	env.opts = { tray = true, grab = true, layout = "qwerty", dry_run = false }
	env.device, env.mapping_count, env.config_path, env.SCRIPT_DIR = "/controlled/event0", 1, "/controlled/config.toml", "/controlled/driver"
	observed.stages = {}
	env.BootProfiler = { stage = function(name)
		observed.stages[#observed.stages + 1] = "open " .. name
		if name == "input hooks" then native_callback("input.stage") end
	end, stage_done = function(name) observed.stages[#observed.stages + 1] = "close " .. name end, complete = function() record("boot.complete"); native_callback("boot.complete"); return options.boot_ms or 0 end, elapsed_ms = function() return 0 end }
	env.Logger = { info = function(_, message)
		if message == "Keyboard hook started in %s mode." then native_callback("hook.log") end
	end, error = function(_, message)
		if tostring(message):find("Diagnostic snapshot", 1, true) then observed.snapshot_errors = (observed.snapshot_errors or 0) + 1 end
	end, warn = function(_, message)
		observed.warnings[#observed.warnings + 1] = tostring(message)
	end, debug = noop, success = function(_, message)
		if tostring(message):find("Daemon ready (", 1, true) then record("daemon.ready"); native_callback("daemon.ready") end
	end, flush_repeats = noop }
	if options.terminal_logger_throws then env.Logger.error = function() error("controlled terminal logger failure", 0) end end
	env.tray_menu = { start = function() ui("tray"); return true end,
		setFallbackMenu = function(_, _, quit) observed.tray_quit = quit end, pump = noop, destroy = noop }
	-- The start-up line reads the feature switch before the engine state.
	env.TapHold = { feature_enabled = function() return true end, is_active = function() return true end }
	env.MagicKey = { get = function() return "★" end, init = noop }
	-- The typing path's settings and catalogues are read before the hook starts.
	env.RepeatKey = { is_enabled = function() record("typing.repeat_key"); return false end }
	env.tap_keys = { keys = function() record("typing.tap_keys"); return {} end }
	env.keystats = { hold_accounting_token = noop, pump_flush = noop,
		bind_pointer_position = function() record("metrics.pointer_bound") end,
		load_media_policy = function() record("typing.media_policy") end,
		get_categories = function() return {} end,
		get_session_stats = function() return { keystrokes = 0, words = 0, duration_ms = 0 } end,
		is_collecting = function() return false end }
	env.capture_owned_scancodes = {}
	env.script_actions = { is_paused = function() return false end }
	env.secure_focus_guard = { has_context_operation = function() return false end, blocks_text = function() return false end,
		prime = function() record("focus.prime"); return false end }
	env.engine = { reset = function() observed.automation = observed.automation + 1 end }
	env.perform_reload = function() return true end
	env.DiagnosticSnapshot = { prepare = function()
		record("diagnostics.prepare"); native_callback("diagnostics.prepare")
		observed.snapshot_prepared_under_grab = observed.grabbed
		if options.snapshot_prepare_throws then error("controlled diagnostic discovery refusal", 0) end
		return function(ctx)
			record("diagnostics"); observed.snapshot_boot_ms = ctx.boot_ms
		end
	end }
	env.emit_diagnostic_snapshot = function(boot_ms, _, _, prepared)
		if prepared then prepared({ boot_ms = boot_ms }) end
	end
	-- The real clock: the metrics' desktop source is handed it at startup.
	env.Monotonic = require("core.logger.engine.monotonic")
	env.RuntimeGuard = { call = function(_, callback) callback(); return true end, optional_require = function() return nil end }
	env.webview_manager = { set_daemon_state = function(state) observed.daemon_state = state end,
		show = function()
			ui("onboarding")
			env.input_capture_gate.acquire("onboarding", 1)
			return true
		end }
	env.file_watchers = { start = function()
		ui("watchers"); observed.services = true
	end, stop = function() record("watchers.stop") end, has_inotify = function() return true end }
	env.require = function(name)
		if name == "core.lifecycle.engine.shutdown.signal_handlers" then
			return { start = function(callbacks)
				observed.callbacks = callbacks; observed.signals_active = true; record("signals.start")
				return not options.signal_refused, "controlled signal admission refusal"
			end, stop = function()
				record("signals.stop"); observed.signal_stops = observed.signal_stops + 1
				observed.signals_active = false; return true
			end }
		elseif name == "core.ui.engine.gui_stack" then
			-- The desktop toolkit is present: its refusal has its own cases
			-- (tests/unit/core/lifecycle/test_gui_stack.lua).
			return { check_at_start = function() record("gui_stack"); return nil end }
		elseif name == "tray.host_check" then
			-- The tray host check is only scheduled at startup (its own cases:
			-- tests/unit/platform/system/test_tray_host_check.lua).
			return { schedule = function(deps)
				record("tray.host_check"); observed.tray_host_check = deps; return true
			end }
		elseif name == "tray.adapters.status_notifier_host" then
			return { probe = function() return nil, "controlled session" end }
		elseif name == "core.timing.engine.timings" or name == "platform.input.hook_supervisor"
			or name == "platform.input.hook_restart" then
			return require(name)
		elseif name == "tap_hold.ui.remap_capability" then
			-- The idle loop's greying follow-up: nothing registers it in this
			-- sequence, so its poll answers no change (its own cases:
			-- tests/unit/keyboard/tap_hold/test_capability.lua).
			return require(name)
		elseif name == "core.lifecycle.engine.driver_control" then
			-- The local reload control starts once the daemon is ready.
			return { start = function(control_options)
				observed.driver_control = control_options
				return { handle = function() return false end, stop = function() return true end }
			end }
		elseif name == "updater.engine.boot_ready" then
			-- The update watcher that started this daemon is told once it is ready.
			return { report = function(reason)
				observed.boot_ready_reason = reason; record("updater.boot_ready"); return false
			end, report_quit = function(reason)
				observed.boot_quit_reason = reason; record("updater.boot_quit"); return false
			end }
		elseif name == "metrics.adapters.wpm_surface" then
			-- The floating WPM widget pumps its own window, tray or not.
			return { pump = function() record("wpm.pump"); return 0 end }
		elseif name == "metrics.engine.typed_input_withheld" then
			-- The session's withheld-input summary is logged as the daemon exits; each
			-- withheld character is told as it happens from ready until that exit.
			return { summary = function() record("withheld.summary"); return "controlled withheld summary" end,
				set_observer = function(observer)
					observed.withheld_observer = observer
					record(observer and "withheld.observe" or "withheld.unobserve")
				end }
		elseif name == "core.timing.engine.reload_timing" then
			-- The Reload this boot completes is reported once the boot is complete.
			return { complete = function() record("reload.complete"); return nil end }
		elseif name == "diagnostics.engine.field_run.field_run" then
			-- The collector's no-click field run starts beside the reload control.
			return { start = function(field_options)
				observed.field_run = field_options
				return { stop = function() return true end }
			end }
		elseif name == "diagnostics.ui.field_check.field_report" then
			-- An in-app field report the previous daemon died under is told after the field run starts.
			return { show_interrupted_run = function() record("field_report.interrupted"); return false end }
		elseif name == "metrics.engine.system.topology_metrics" then
			-- Window topology binds its X11 source at startup and closes its capture interval at stop.
			return { bind_topology_source = noop, daemon_tick = noop, daemon_stop = noop }
		elseif name == "shortcuts.engine.personal_shortcuts" then
			-- The user's personal source runs once, at the end of the services.
			return { load = function() record("personal_shortcuts"); return true end }
		elseif name == "shortcuts.engine.sequences" then
			-- The double taps and chord sequences start with the keyboard slots
			-- (their own cases: tests/unit/shortcuts/sequences).
			return { start = noop, stop = noop, on_physical = noop, on_key = function() return false end }
		elseif name == "shortcuts.engine.sequences_start" then
			return { start = noop }
		elseif name == "shortcuts.engine.timed_pause_owner" then
			-- The hotstring search's timed pause binds to the script actions.
			return { install = noop, changed = noop }
		elseif name == "metrics.engine.system.session_sources" then
			-- The real binding: what this session lacks is written in the log.
			local module = assert(io.open(assert(package.searchpath(name, package.path)), "rb"))
			local text = module:read("*a"); module:close()
			return compile(text)()
		elseif name == "core.logger.engine.shim" then
			return env.Logger
		elseif name == "gestures.adapters.workspace_switcher" then
			-- No X11 desktop in the fixture: the Wayland workspace reader is asked,
			-- and this session has none (its own cases: test_workspace_switcher).
			return { current_workspace_source = function() record("workspace.source"); return nil, "unsupported" end }
		elseif name == "metrics.engine.tap_click_sources" then
			-- The touchpad tap count binds its sources into keystats (its own
			-- cases: test_keystats_pointer_metrics, test_tap_to_click_setting).
			return { bind = noop }
		elseif name == "luv" then
			return { os_getpid = function() return 4242 end }
		elseif name == "platform.input.access" then
			return { missing_program = function() return nil end, report = function() observed.access_reported = true; return 1 end }
		elseif name == "core.i18n.engine.i18n" then
			return { init = noop, set_display_provider = noop, get = function(key) return key end }
		elseif name == "core.logger.engine.perf_counters" then
			-- The real counters: the exit path flushes their last interval.
			return require(name)
		elseif name == "core.lifecycle.engine.dev_source" then
			-- An installed daemon: no developer root, no source watchers.
			return { root = function() return nil end, is_active = function() return false end,
				source_dirs = function() return nil end, DRIVER_SUBPATH = "/apps/ergoptia/src/linux" }
		elseif name == "core.ui.engine.display_server" then
			-- A Wayland session unless the case asks for X11.
			return { is_wayland = function() return options.display ~= "x11" end }
		elseif name == "settings.engine.paths" then
			return { config = function() return "/controlled/config.toml" end }
		elseif name == "hotstrings.engine.word_reset" then
			-- The typing path's settings are read once before the hook starts,
			-- not on the first key (its own case: tests/e2e first-key reads).
			return { current = function() record("typing.settings"); return {} end }
		elseif name == "hotstrings.engine.expander.reminder" or name == "dictionary.engine.daemon_start" then
			-- Their work is deferred past this slice.
			return { start = noop, before_key = noop, take_back = noop }
		elseif name == "clipboard.engine.history_owner" then
			-- Its own lifecycle: tests/unit/clipboard/engine/test_history_owner.lua.
			return { start = function() record("clipboard.history") end, stop = noop, session_left = noop }
		elseif name == "widgets.ui.desk" then
			-- Its own cases: test_desktop_widgets_desk, test_desktop_widgets_surface.
			return { start = function() record("desktop.widgets") end }
		elseif name == "onboarding.ui.startup" then
			return { run = function(opts)
				opts.open = function() return nil, "controlled missing config", 2 end
				return Onboarding.run(opts)
			end }
		elseif name == "core.fs.adapters.storage" then
			-- An empty store: the wizard asked for no import before this start.
			return { get = function(_, default) return default end,
				delete = function() error("nothing pending may be deleted", 0) end }
		elseif name == "onboarding.engine.import_request" then
			-- The real request over that store (its own cases: test_import_request).
			return ImportRequest
		elseif name == "onboarding.engine.widgets_request" then
			return WidgetsRequest
		end
		error("Unexpected startup dependency: " .. tostring(name), 0)
	end
	env.os = setmetatable({ exit = function(code) error("controlled process exit " .. tostring(code), 0) end }, { __index = os })
	env.CrashReporter = { remove_legacy_dumps = function() observed.legacy_dump_cleanups = (observed.legacy_dump_cleanups or 0) + 1; return 0 end,
		protect = function(_, callback)
		local ok, failure = pcall(callback)
		observed.protected_error = failure
		-- The protected Main frame, including its native constructor, has unwound.
		observed.preparing = false
		if options.reporter_throws then error("controlled crash reporter failure after unwind", 0) end
		return ok, failure
	end }
	local run = coroutine.create(function()
		return pcall(compile("local function main()\n" .. installer .. "\n" .. source:sub(first, last - 1)
			.. "\nend\n" .. source:sub(terminal)))
	end)
	local resumed, result, detail = coroutine.resume(run)
	observed.resumed = resumed
	observed.blocked = coroutine.status(run) == "suspended"
	if observed.blocked then observed.error = result
	elseif resumed then observed.ok, observed.error = result, detail
	else observed.ok, observed.error = false, result end
	return observed
end

return M
