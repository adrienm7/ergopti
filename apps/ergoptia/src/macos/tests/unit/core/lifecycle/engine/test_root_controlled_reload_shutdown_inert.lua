--- tests/unit/core/lifecycle/engine/test_root_controlled_reload_shutdown_inert.lua

--- ==============================================================================
--- MODULE: Root controlled-reload shutdown handoff
--- DESCRIPTION:
--- Loads the real root init chunk through its first-run early return, then drives
--- the real TerminationCoordinator and the actual hs.shutdownCallback installed
--- by init.lua. A controlled finalizer has already closed the asynchronous logger
--- and fenced the exact Karabiner lease when native hs.reload triggers that
--- callback; a second teardown would reopen the synchronous logger and request
--- the same lease again. Uncontrolled shutdown must remain active.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The declared base expansion delay, read through the real reader before the
-- fixture replaces it.
local EXPANSION_DELAY = require("menu.engine.manifest_reader").default_for("hotstrings.expansion_delay")
-- The declared log level the root chunk restores at boot (init.lua), read the
-- same way.
local LOG_LEVEL_PATH = require("settings._generated.keys").KEY.SCRIPT_LOG_LEVEL
local LOG_LEVEL_ENTRY = require("menu.engine.manifest_reader").find_entry_by_path(LOG_LEVEL_PATH)

local MODULE_NAMES = {
	"hs",
	"tests.stubs.hs",
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"platform.input.keyboard_geometry",
	"platform.input.synthetic_input",
	"keyboard.adapters.karabiner.ke_lifecycle",
	"keyboard.adapters.karabiner.lease_controller",
	"core.logger.engine.boot_profiler",
	"core.logger.adapters.boot_journal",
	"core.i18n.engine.i18n",
	"core.i18n.engine.locale",
	"diagnostics.engine.reports.crash_reporter",
	"core.lifecycle.engine.reload.guard",
	"core.lifecycle.engine.reload.pause_handoff",
	"core.fs.adapters.storage",
	"core.lifecycle.engine.shutdown.emergency_exit",
	"core.lifecycle.engine.shutdown.termination_coordinator",
	"core.lifecycle.engine.shutdown.teardown_transaction",
	"core.lifecycle.engine.startup_transaction",
	"settings.engine.paths",
	"core.fs.engine.paths",
	"hotstrings.engine.catalogue.config",
	"settings.engine.factory_reset_journal",
	"gestures.engine",
	"hotstrings.engine.expander",
	"menu.engine.manifest_reader",
	"core.text.engine.toml_codec.writer",
	"shortcuts.engine",
	"hotstrings.engine.dynamic",
	"core.fs.adapters.toml_cache",
	"core.text.engine.toml.reader",
	"core.timing.engine.timings",
	"core.lifecycle.engine.launcher_guard",
	"core.fs.adapters.file_system",
	"keyboard.engine",
	"tap_hold.engine.file",
	-- Initialized once per boot: a real reload starts a fresh Lua state.
	"settings.engine.registry_cache",
	"menu.ui",
	"ai.ui.menu",
	"ai.engine.local_servers.mlx_deps_checker",
	"ai.engine.ollama.deps_checker",
	"ai.engine.api.backend_detector",
	"core.ui.engine.notifications",
	"diagnostics.ui.error_dialog",
	"menu.engine.ui_restore",
	"onboarding.ui",
}

-- The stubbed hs module has no source file; every other name is a real module
-- whose per-boot state the fixture resets.
local VIRTUAL_MODULE_NAMES = { hs = true }

--- Raises when a reset name no longer resolves: a moved module leaves a stale
--- name here, its state then survives into the next boot of the same Lua state
--- and a once-per-boot initializer refuses the second boot.
local function assert_reset_names_resolve()
	for _, name in ipairs(MODULE_NAMES) do
		if not VIRTUAL_MODULE_NAMES[name] then
			local path, missing = package.searchpath(name, package.path)
			helpers.assert_not_nil(path, "stale per-boot module name " .. name .. ": " .. tostring(missing))
		end
	end
end

local function run_isolated(options, assertions)
	if type(options) == "function" then
		assertions = options
		options = {}
	end
	options = options or {}
	assert_reset_names_resolve()
	local saved_modules = {}
	for _, name in ipairs(MODULE_NAMES) do saved_modules[name] = package.loaded[name] end
	local saved_globals = {
		hs = rawget(_G, "hs"),
		keymap = rawget(_G, "keymap"),
		report_crash = rawget(_G, "ergopti_report_crash"),
		script_watchers = rawget(_G, "script_watchers"),
	}
	local saved_path = package.path
	local saved_os_exit = os.exit
	local searchers = package.searchers or package.loaders
	local saved_searchers = {}
	for index, searcher in ipairs(searchers or {}) do saved_searchers[index] = searcher end

	local ok, err = xpcall(function()
		package.loaded["tests.stubs.hs"] = nil
		local hs_stub = require("tests.stubs.hs")
		hs_stub.__reset()
		local state = {
			logs = {},
			post_stop_logs = 0,
			logger_stopped = false,
			logger_stop_calls = 0,
			fatal_exit_calls = 0,
			drain_calls = 0,
			cancel_all_calls = 0,
			native_reload_calls = 0,
			lease_init_queries = 0,
			lease_status_queries = 0,
			revoke_calls = 0,
			revoke_reasons = {},
			teardown_local_calls = 0,
			mlx_stop_calls = 0,
			reload_marks = 0,
			reload_clears = 0,
			onboarding_runs = 0,
			error_dialog_inits = 0,
			error_dialog_calls = {},
		}

		local Logger = {}
		local function log(_module_name, message, ...)
			if state.logger_stopped then state.post_stop_logs = state.post_stop_logs + 1 end
			local rendered = tostring(message)
			if select("#", ...) > 0 then
				local formatted, value = pcall(string.format, rendered, ...)
				if formatted then rendered = value end
			end
			state.logs[#state.logs + 1] = rendered
		end
		for _, name in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
			Logger[name] = log
		end
		function Logger.initialize_privacy(raw)
			helpers.assert_type(raw, "string", "The root owns a complete canonical policy read before logging")
			helpers.assert_eq(state.privacy_policy_reads, 1, "Privacy uses the actual adapter reader once")
			helpers.assert_eq(state.privacy_policy_read_complete, true, "Read and close commit before privacy initialization")
			helpers.assert_eq(#state.logs, 0, "Bootstrap admits privacy before publishing a logger message")
			state.privacy_initializations = (state.privacy_initializations or 0) + 1
		end
		function Logger.set_level() return true end
		function Logger.apply_level_setting(_, entry)
			helpers.assert_true(entry == LOG_LEVEL_ENTRY, "The root restores the level through its manifest declaration")
			return { level = entry.default }
		end
		function Logger.init_log_path() return true end
		function Logger.logs_dir() return "/virtual/logs/" end
		function Logger.classify_async_sink_boot_environment() return "managed" end
		function Logger.start_async_sink() return true end
		function Logger.enable_repeat_collapsing() return true end
		function Logger.install_runtime_error_capture() return true end
		function Logger.set_async_sink_failure_handler(handler)
			state.async_failure_handler = handler
			return true
		end
		function Logger.set_error_notification_handler(handler)
			state.notification_handler = handler
			return true
		end
		function Logger.begin_async_sink_shutdown(callback)
			state.drain_calls = state.drain_calls + 1
			callback(true)
			return true
		end
		function Logger.stop_async_sink()
			state.logger_stop_calls = state.logger_stop_calls + 1
			state.logger_stopped = true
			return true
		end

		local reload_marked = false
		local ReloadGuard = {
			clear = function()
				reload_marked = false
				state.reload_clears = state.reload_clears + 1
				return true
			end,
			clear_silent = function() reload_marked = false end,
			mark_reload = function()
				reload_marked = true
				state.reload_marks = state.reload_marks + 1
				return true
			end,
			is_reloading = function() return reload_marked end,
			-- The reload's duration: recorded at the reload call, taken back at boot
			mark_started = function(epoch_ms) state.reload_started_ms = epoch_ms end,
			take_started = function() return nil end,
		}

		local LeaseController = {
			is_initialized = function()
				state.lease_init_queries = state.lease_init_queries + 1
				return true
			end,
			status = function()
				state.lease_status_queries = state.lease_status_queries + 1
				return "running"
			end,
			stop = function(reason, callback)
				state.revoke_calls = state.revoke_calls + 1
				state.revoke_reasons[#state.revoke_reasons + 1] = reason
				callback(true, "controller-fenced")
				return true
			end,
		}
		local Karabiner = {
			revoke = function(reason, callback)
				state.revoke_calls = state.revoke_calls + 1
				state.revoke_reasons[#state.revoke_reasons + 1] = reason
				callback(true, "module-fenced")
				return true
			end,
			teardown_local = function()
				state.teardown_local_calls = state.teardown_local_calls + 1
				return true
			end,
		}
		local MenuLLM = {
			stop_mlx_server = function(callback)
				state.mlx_stop_calls = state.mlx_stop_calls + 1
				if type(callback) ~= "function" then
					state.mlx_missing_callback = true
					return false
				end
				if options.mlx_stop_mode == "deferred" then
					state.mlx_stop_callback = callback
					return true
				end
				callback(true, "fixture MLX listener absent")
				return true
			end,
			terminate_helper_processes = function() return true end,
			retire_owned_ollama = function(callback) callback(true, "fixture daemon retired"); return true end,
			terminate_orphan_mlx_server = function() return true end,
		}

		-- Use the real adapter reader without importing another logger owner or
		-- admitting native journal writes in this controlled root fixture.
		local journal_source, journal_err = helpers.read_driver_unit("function M.read_privacy_policy(shared_root)")
		helpers.assert_not_nil(journal_source, tostring(journal_err))
		local journal_factory, journal_load_err = load(journal_source, "owned boot journal", "t", setmetatable({
			require = function(name)
				helpers.assert_eq(name, "core.logger.engine.logger", "The bootstrap reader imports only this captured logger")
				return Logger
			end,
		}, { __index = _G }))
		helpers.assert_not_nil(journal_factory, tostring(journal_load_err))
		local JournalReader = journal_factory()

		local fakes = {
			["core.logger.engine.logger"] = Logger,
			["core.events.timer_scheduler"] = {
				cancelAll = function()
					state.cancel_all_calls = state.cancel_all_calls + 1
					return true
				end,
				-- The wall clock the reload duration is measured with
				now = function() return 1000 end,
			},
			["platform.input.synthetic_input"] = {
				when_idle = function(callback)
					callback()
					return true
				end,
			},
			["keyboard.adapters.karabiner.ke_lifecycle"] = { HS_BOOT_READY_SETTING_KEY = "test.boot.ready" },
			["keyboard.adapters.karabiner.lease_controller"] = LeaseController,
			["core.logger.engine.boot_profiler"] = {
				begin = function() end,
				trace_requires = function() end,
				stage = function() end,
				sub = function() end,
				mark = function() end,
				complete = function() end,
				current_stage = function() return "fixture stage" end,
				is_complete = function() return false end,
			},
			["core.logger.adapters.boot_journal"] = {
				read_privacy_policy = function(shared_root)
					state.privacy_policy_reads = (state.privacy_policy_reads or 0) + 1
					local raw = JournalReader.read_privacy_policy(shared_root)
					state.privacy_policy_read_complete = true
					return raw
				end,
				append = function(_, message)
					state.boot_journal_messages = state.boot_journal_messages or {}
					state.boot_journal_messages[#state.boot_journal_messages + 1] = message
					return true
				end,
				record_native_scripting_state = function(runtime)
					state.scripting_state_calls = (state.scripting_state_calls or 0) + 1
					state.scripting_state_runtime = runtime
					if options.scripting_state_mode == "throw" then error("controlled observer refusal") end
					if options.scripting_state_mode == "nil" then return nil end
					if options.scripting_state_mode == "truthy" then return 1 end
					return options.scripting_state_mode ~= "false"
				end,
				set_user_log_ready = function() end,
				describe_path = function() return "folder" end,
			},
			["core.i18n.engine.i18n"] = {
				set_locale_injector = function() end,
				init = function() return true end,
				adopt_saved_locale = function() return false end,
				get = function(key) return tostring(key) end,
			},
			["core.i18n.engine.locale"] = {
				set_locale = function() end,
				set_display_provider = function() end,
			},
			["diagnostics.engine.reports.crash_reporter"] = {
				report = function() return {} end,
				prompt_user = function() end,
			},
			["core.lifecycle.engine.reload.guard"] = ReloadGuard,
			["core.lifecycle.engine.shutdown.emergency_exit"] = { request = function() return true end },
			["core.lifecycle.engine.startup_transaction"] = {},
			-- The boot lets config.toml's [script] rows win once the path resolves.
			["updater.engine.config_backup"] = { recover = function() end, tell_undone = function() end },
			["settings.engine.scope.script_scope"] = { adopt_configured = function() return {} end },
			["settings.engine.paths"] = {
				init = function() return true end,
				get_config_dir = function() return "/virtual/config" end,
				get_logs_dir = function() return "/virtual/logs/" end,
				get = function(name) return "/virtual/" .. tostring(name) end,
			},
			["settings.engine.factory_reset_journal"] = {
				path_for = function(config_path)
					if type(config_path) ~= "string" or config_path == "" then return nil end
					return config_path .. ".ergopti-reset-journal-v1.json"
				end,
				create = function(journal_path)
					if type(journal_path) ~= "string" or journal_path == "" then
						return nil, "journal path must be a non-empty string"
					end
					return {
						reconcile = function() return true end,
						prepare = function() return true end,
						mark_commit = function() return true end,
						mark_prepared = function() return true end,
						clear = function() return true end,
					}
				end,
			},
			["gestures.engine"] = {
				stop = function() return true end,
				restore_all_overrides = function() return true end,
			},
			["hotstrings.engine.expander"] = {
				get_trigger_char = function() return "★" end,
				stop = function() return true end,
			},
			["menu.engine.manifest_reader"] = {
				-- The real cold hotstring controller reads the base expansion
				-- delay from the manifest (31372616); every other read is the
				-- trigger character the boot asks for.
				default_for = function(path)
					if path == "hotstrings.expansion_delay" then
						return EXPANSION_DELAY
					end
					return "★"
				end,
				has_default = function() return false end,
				find_entry_by_path = function(path)
					if path ~= LOG_LEVEL_PATH then error("no other manifest entry in shutdown fixture: " .. tostring(path)) end
					return LOG_LEVEL_ENTRY
				end,
				sparse_operation = function() error("no configuration write in shutdown fixture") end,
			},
			["shortcuts.engine"] = {
				stop = function() return true end,
				is_pause_wanted = function() return options.paused == true end,
				pause_chords_text = function() return "chords of pause time" end,
			},
			["hotstrings.engine.dynamic"] = {},
			["core.fs.adapters.toml_cache"] = { init = function() return true end },
			["core.text.engine.toml.reader"] = {
				set_cache_provider = function() end,
				-- The real cold hotstring controller grants terminal admission before
				-- its init phase. Its mandatory shipped defaults still need a real,
				-- acknowledged parser; this fixture never opens a user override file.
				parse = function(path) return require("core.text.engine.toml_codec.reader").parse(path) end,
			},
			-- Keep these deadlines independent of the native timing loader; the root
			-- coordinator reads no other timing in this early-boot fixture.
			["core.timing.engine.timings"] = {
				sec = function(section, key)
					local name = section .. "." .. key
					helpers.assert_true(name == "ui.user_quit_deadline_ms" or name == "ui.reload_deadline_ms", name)
					return 12
				end,
			},
			["core.lifecycle.engine.launcher_guard"] = {
				init = function() return true end,
				stop = function() return true end,
			},
			["core.fs.adapters.file_system"] = {},
			["keyboard.engine"] = Karabiner,
			-- The boot carries an old config_karabiner.toml over before the config
			-- migration; this fixture has no file system, hence no old file.
			["tap_hold.engine.file"] = {
				config_toml_path_for = function() return "/virtual/ConfigTomlPath" end,
				import_legacy = function() return true, "none" end,
			},
			["menu.ui"] = { stop_watchers = function() return true end },
			["ai.ui.menu"] = MenuLLM,
			["ai.engine.local_servers.mlx_deps_checker"] = {},
			["ai.engine.ollama.deps_checker"] = {},
			["ai.engine.api.backend_detector"] = {},
			["core.ui.engine.notifications"] = { notify = function() return true end },
			["diagnostics.ui.error_dialog"] = {
				init = function()
					state.error_dialog_inits = state.error_dialog_inits + 1
					return true
				end,
				on_error = function(module_name, template, message)
					state.error_dialog_calls[#state.error_dialog_calls + 1] = { module_name, template, message }
					return true
				end,
			},
			["menu.engine.ui_restore"] = {},
			["onboarding.ui"] = {
				should_run = function() return true end,
				run = function()
					state.onboarding_runs = state.onboarding_runs + 1
					return true
				end,
			},
		}

		for _, name in ipairs(MODULE_NAMES) do package.loaded[name] = nil end
		package.loaded["tests.stubs.hs"] = hs_stub
		package.loaded["hs"] = hs_stub
		for name, module in pairs(fakes) do package.loaded[name] = module end
		-- Exercise the production coordinator and teardown transaction, with only
		-- their native boundaries replaced by the fakes above.
		package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = nil
		package.loaded["core.lifecycle.engine.shutdown.teardown_transaction"] = nil

		_G.hs = hs_stub
		_G.script_watchers = {}
		os.exit = function(code)
			state.fatal_exit_calls = state.fatal_exit_calls + 1
			state.fatal_exit_code = code
			return true
		end
		hs_stub.reload = function(...)
			state.native_reload_calls = state.native_reload_calls + 1
			state.native_reload_args = table.pack(...)
			hs_stub.shutdownCallback()
			return true
		end

		local source, source_err = helpers.read_driver_unit(
			"hs.shutdownCallback = shutdown_all_resources"
		)
		helpers.assert_not_nil(source, tostring(source_err))
		source = source:gsub("^\239\187\191", "")
		local chunk, load_err = load(
			source,
			"@" .. helpers.driver_root() .. "root_boot_chunk",
			"t",
			_G
		)
		helpers.assert_not_nil(chunk, tostring(load_err))
		-- init.lua re-runs itself under the boot guard and returns at once when it
		-- is not the guarded run, so the fixture boots it the way the guard does:
		-- the real guard, with only the file load replaced by the truncated chunk.
		-- A failure is re-raised with its stack instead of reaching the reporter.
		package.loaded["core.lifecycle.engine.boot_guard"] = nil
		local BootGuard = require("core.lifecycle.engine.boot_guard")
		local booted = BootGuard.run(helpers.driver_root() .. "root_boot_chunk", {
			loadfile = function() return chunk end,
			report = function() return false end,
		})
		helpers.assert_true(booted, "the guarded root boot chunk must return normally")
		helpers.assert_eq(state.privacy_policy_reads, 1)
		helpers.assert_eq(state.privacy_initializations, 1)
		helpers.assert_eq(state.fatal_exit_calls, 0, "The fixture must not accidentally take the privacy-abort route")
		helpers.assert_eq(state.onboarding_runs, 1,
			"the fixture must stop root boot before any input subsystem starts")
		helpers.assert_type(hs_stub.shutdownCallback, "function")

		assertions(state, hs_stub)
	end, debug.traceback)

	package.path = saved_path
	os.exit = saved_os_exit
	if searchers then
		for index = #searchers, 1, -1 do searchers[index] = nil end
		for index, searcher in ipairs(saved_searchers) do searchers[index] = searcher end
	end
	for _, name in ipairs(MODULE_NAMES) do package.loaded[name] = saved_modules[name] end
	_G.hs = saved_globals.hs
	_G.keymap = saved_globals.keymap
	_G.ergopti_report_crash = saved_globals.report_crash
	_G.script_watchers = saved_globals.script_watchers
	if not ok then error(err, 0) end
end

helpers.describe("init: controlled reload owns the native shutdown handoff", function()
	helpers.it("hands every logged ERROR to the error window, template included (error-dialog-macos)", function()
		run_isolated(function(state)
			helpers.assert_eq(state.error_dialog_inits, 1, "init.lua must initialise the error window once")
			helpers.assert_eq(type(state.notification_handler), "function",
				"init.lua must register the logger's error handler")
			helpers.assert_eq(state.notification_handler("keystats", "Flush failed: disk full", "Flush failed: %s"), true,
				"the handler reports the error as handled")
			helpers.assert_eq(state.error_dialog_calls, { { "keystats", "Flush failed: %s", "Flush failed: disk full" } },
				"the error window receives the module, the template and the message")
		end)
	end)
	helpers.it("leaves the pause of the reloading driver to the next one, and only then (reload-pause)", function()
		for label, case in pairs({
			["reload while paused"] = { paused = true, restored = true },
			["reload while awake"] = { paused = false, restored = false },
			-- An exit that overtakes the reload starts the next driver awake.
			["reload while paused, then quit"] = { paused = true, quits = true, restored = false },
		}) do
			run_isolated({ paused = case.paused, mlx_stop_mode = "deferred" }, function(state, hs_stub)
				local requested, held, released = 0, nil, 0
				local successor = {
					hold_pause_chords = function(text) held = text; return true end,
					release_pause_chords = function() released = released + 1 end,
					is_paused = function() return false end,
					pause_all = function() requested = requested + 1; return true end,
				}
				hs_stub.reload("reload-pause")
				helpers.assert_eq(state.reload_marks, 1, label)
				if case.quits then
					helpers.assert_eq(require("core.lifecycle.engine.shutdown.termination_coordinator").request_exit("quit", 0),
						true, label .. ": the quit takes the reload over")
				end
				local handoff = require("core.lifecycle.engine.reload.pause_handoff")
				helpers.assert_eq(handoff.hold_chords(successor), case.restored, label)
				helpers.assert_eq(held, case.restored and "chords of pause time" or nil, label)
				helpers.assert_eq(handoff.restore(successor), case.restored, label)
				helpers.assert_eq({ requested, released }, { case.restored and 1 or 0, 1 }, label)
			end)
		end
	end)

	helpers.it("awaits the real root MLX callback before final teardown and reload (HS-008)", function()
		run_isolated({ mlx_stop_mode = "deferred" }, function(state, hs_stub)
			local accepted = hs_stub.reload("mlx-callback-pending")
			helpers.assert_eq(accepted, true)
			local Hotstrings = require("hotstrings.engine.catalogue.config")
			helpers.assert_nil(Hotstrings.get_override_path(), "the real first-run controller is still uninitialized")
			helpers.assert_nil(Hotstrings.capture_terminal_admission(), "root holds the exact cold admission during MLX cleanup")
			helpers.assert_eq(Hotstrings.init({ override_path = "/virtual/hotstrings_config.toml",
				toml_resolver = function() return nil end }), false,
				"a delayed root terminal cannot admit a new override publisher")
			helpers.assert_nil(Hotstrings.get_override_path())
			helpers.assert_eq(state.mlx_stop_calls, 1)
			helpers.assert_eq(type(state.mlx_stop_callback), "function")
			helpers.assert_eq(state.drain_calls, 0,
				"the logger cannot drain before exact MLX listener settlement")
			helpers.assert_eq(state.cancel_all_calls, 0)
			helpers.assert_eq(state.logger_stop_calls, 0)
			helpers.assert_eq(state.native_reload_calls, 0,
				"the native reload cannot run while the MLX task callback is pending")
			helpers.assert_eq(state.fatal_exit_calls, 0,
				"pending MLX teardown cannot be misclassified as a fatal failure")

			local exact_callback = state.mlx_stop_callback
			helpers.assert_eq(exact_callback(true, "fixture MLX listener absent"), true)
			helpers.assert_eq(state.mlx_stop_calls, 1,
				"the callback-driven retry must consume the settled gate without re-signalling")
			helpers.assert_eq(state.drain_calls, 1)
			helpers.assert_eq(state.cancel_all_calls, 1)
			helpers.assert_eq(state.logger_stop_calls, 1)
			helpers.assert_eq(state.native_reload_calls, 1)
			helpers.assert_eq(state.fatal_exit_calls, 0)

			exact_callback(true, "duplicate")
			helpers.assert_eq(state.native_reload_calls, 1)
			helpers.assert_eq(state.post_stop_logs, 0,
				"a duplicate MLX callback cannot reopen the finalized logger")
		end)
	end)

	helpers.it("reloads natively once when MLX cleanup is refused (HS-008)", function()
		run_isolated({ mlx_stop_mode = "deferred" }, function(state, hs_stub)
			helpers.assert_eq(hs_stub.reload("mlx-cleanup-refused"), true)
			helpers.assert_eq(type(state.mlx_stop_callback), "function")
			helpers.assert_eq(state.drain_calls, 0)

			local exact_callback = state.mlx_stop_callback
			helpers.assert_eq(exact_callback(false, "cleanup_refused"), false)
			-- A reload replaces its Lua state natively instead of losing the app
			-- (reload-teardown-failed); an exit keeps the fatal backstop
			helpers.assert_eq(state.native_reload_calls, 1,
				"a negative exact teardown terminal must leave pending state through a native reload")
			helpers.assert_eq(state.fatal_exit_calls, 0)
			helpers.assert_eq(state.drain_calls, 0,
				"logger drain cannot start after listener absence was refused")
			helpers.assert_eq(state.logger_stop_calls, 0)

			exact_callback(false, "duplicate")
			helpers.assert_eq(state.native_reload_calls, 1,
				"the same shutdown waiter cannot publish two negative terminals")
			helpers.assert_eq(state.fatal_exit_calls, 0)
		end)
	end)

	helpers.it("keeps uncontrolled shutdown active but makes the post-finalizer callback inert", function()
		run_isolated(function(state, hs_stub)
			hs_stub.shutdownCallback()
			helpers.assert_eq(state.revoke_calls, 1,
				"an uncontrolled quit must still request the exact managed lease fence")
			helpers.assert_eq(state.revoke_reasons[1], "hammerspoon_quit")
			helpers.assert_true(#state.logs > 0,
				"the uncontrolled backstop must retain its shutdown diagnostics")

			local revokes_before_reload = state.revoke_calls
			local lease_queries_before_reload = state.lease_status_queries
			local accepted = hs_stub.reload("causal-reload")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(state.reload_marks, 1)
			helpers.assert_eq(state.drain_calls, 1)
			helpers.assert_eq(state.cancel_all_calls, 1)
			helpers.assert_eq(state.logger_stop_calls, 1)
			helpers.assert_eq(state.native_reload_calls, 1)
			helpers.assert_eq(state.native_reload_args[1], "causal-reload")
			helpers.assert_eq(state.revoke_calls, revokes_before_reload + 1,
				"the controlled fence must run once, and native shutdown must not request it again")
			helpers.assert_eq(state.lease_status_queries, lease_queries_before_reload + 1,
				"the callback after finalization must not even query the released lease")
			helpers.assert_eq(state.post_stop_logs, 0,
				"the native callback must not reopen the synchronous logger after final ACK/stop")
		end)
	end)
end)


helpers.describe("init: supplemental scripting state has no boot authority", function()
	for _, mode in ipairs({ "true", "false", "nil", "truthy", "throw" }) do
		helpers.it("keeps the real onboarding and shutdown owner after " .. mode .. " observation", function()
			run_isolated({ scripting_state_mode = mode }, function(state, hs_stub)
				helpers.assert_eq(state.scripting_state_calls, 1, "The managed init calls the actual observer contract once")
				helpers.assert_eq(state.scripting_state_runtime, hs_stub, "The observation receives this exact live runtime")
				helpers.assert_eq(state.onboarding_runs, 1, "The existing first-run owner remains active")
				helpers.assert_eq(state.fatal_exit_calls, 0, "A supplemental observation never kills managed boot")
				local refused = 0
				for _, message in ipairs(state.boot_journal_messages or {}) do
					if message == "Native scripting server witness publication unacknowledged." then
						refused = refused + 1
					end
				end
				helpers.assert_eq(refused, mode == "true" and 0 or 1, "Only strict true acknowledges diagnostic publication")
				hs_stub.shutdownCallback()
				helpers.assert_eq(state.revoke_calls, 1, "The unchanged shutdown owner still fences its actual lease")
			end)
		end)
	end
end)
