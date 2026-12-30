--- tests/support/metrics/engine/context_tracker/private_resume_fixture.lua

--- Drives trusted resume privacy through the real public engine and browser watchers.
local helpers = require("tests.helpers")
local ProvenanceFixture = require("tests.support.metrics.provenance_fixture")
local M = {}
local OWNERS = {
	"metrics.engine.capture.physical_lifecycle_observation",
	"shortcuts.adapters.physical_observation_clock",
	"hs",
	"tests.stubs.hs",
	"lfs",
	"core.fs.engine.native_path",
	"diagnostics.engine.reports.error_description",
	"core.text.engine.number_policy",
	"core.text.engine.toml_codec.source_open",
	"core.logger.engine.logger",
	"menu.engine.manifest_reader",
	"settings.engine.paths",
	"core.ui.engine.dialog_util",
	"core.lifecycle.engine.shutdown.teardown_transaction",
	"metrics.engine.init",
	"metrics.engine.journal.log_manager",
	"metrics.engine.context_tracker",
	"metrics.adapters.kc_bridge",
	"metrics.engine.system.watchers",
	"metrics.engine.journal.timestamp",
	"metrics.engine.capture.physical_accounting_mode",
	"platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance",
	"core.process.adapters.lifecycle",
	"platform.input.keyboard_hook",
	"layouts.adapters.input_source_broker",
	"core.fs.adapters.storage",
	"core.events.timer_scheduler",
	"metrics.engine.aggregator.events",
	"metrics.engine.aggregator.state",
	"metrics.engine.aggregator.core",
	"metrics.engine.aggregator.physical",
	"metrics.ui.metrics_typing.init",
	"metrics.engine",
	"metrics.engine.privacy.context",
	"platform.focus.secure_field_detector",
	"metrics.engine.view.private_window",
	"metrics.engine.metrics",
	"metrics.engine.capture.physical_context_observation",
	"metrics.engine.capture.physical_configuration_observation",
	"metrics.engine.capture.physical_subscription_lifetime",
	"shortcuts.engine.script_control",
	"core.ui.engine.notifications",
	"gestures.engine.engine",
	"gestures.engine.actions",
	"platform.input.key_state",
	"keyboard.engine.layers.script_chord_catalogue",
	"keyboard.engine.layers.script_chords",
	"ai.engine.api.mlx",
	"ai.engine.api.ollama",
	"ai.engine.api.remote",
	"ai.engine.local_servers.warmup_controller",
	"metrics.ui.wpm.menubar",
	"metrics.ui.wpm.widget",
	"keyboard.engine.runtime.onboarding",
	"core.ui.ui.tooltip",
	"core.text.engine.toml.reader",
	"core.text.engine.toml_codec.reader",
	"core.text.engine.toml_codec.bom",
	"core.text.engine.toml_codec.basic_string",
	"core.text.engine.toml_codec.damaged_line",
	"core.text.engine.toml_codec.key_path",
	"core.text.engine.toml_codec.record_scanner",
	"core.logger.engine.shim",
	"platform.input.keycodes.core",
	"platform.input.keycodes",
	"core.text.engine.json",
	-- Optional keymap startup imports survive a rejected parent construction.
	"clipboard.adapters.clipboard",
	"core.fs.adapters.file_system",
	"core.fs.adapters.json_codec",
	"platform.input.keyboard_geometry",
	"core.process.adapters.shell_runner",
	"core.process.adapters.task_environment",
	"platform.input.text_sender",
	"core.ui.adapters.tooltip_renderer",
	"core.lifecycle.engine.compat.utf8",
	"core.lifecycle.engine.core.ollama_runtime_choice",
	"diagnostics.engine.operation_reporter",
	"diagnostics.engine.runtime_log",
	"hotstrings.engine.matcher",
	"hotstrings.engine.priority",
	"hotstrings.engine.languages",
	"hotstrings.engine.catalogue.personal_files",
	"keyboard.engine.capsword_output",
	"core.timing.engine.deferred_work",
	"core.fs.engine.dir",
	"hotstrings.engine.matcher.engine",
	"core.lifecycle.engine.launcher_environment",
	"layouts.engine.layers.control_signals",
	"layouts.engine.layers.terminators",
	"layouts.engine.layers.terminators_catalogue",
	"layouts.engine.utils",
	"ai.engine.settings.enable_admission_core",
	"ai.engine.local_servers.auth",
	"ai.engine.local_servers.discovery",
	"ai.engine.api.parser_core",
	"ai.engine.settings.profile_selector",
	"ai.engine.prediction.prompt_action",
	"ai.engine.prediction.prompt_builder_core",
	"ai.engine.prediction.rewrite",
	"ai.engine.prediction.translate",
	"core.logger.engine",
	"hotstrings.engine.expander.control_sentinels",
	"hotstrings.engine.expander.expander",
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.terminator_replay",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.utils",
	"ai.engine",
	"ai.engine.api.common",
	"ai.engine.api.token_crypto",
	"ai.engine.prediction.app_filter",
	"ai.engine.local_servers.local_servers",
	"ai.engine.ollama.binary",
	"ai.engine.api.parser",
	"ai.engine.settings.profiles",
	"ai.engine.prediction.prompt_builder",
	"ai.engine.api.streaming_handler",
	"keyboard.adapters.karabiner.lease_helper",
	"core.text.engine.utils_core",
}

--- Owns native/cache ports and always retires both public runtimes.
---@param callback function Receives the real public runtime and native controls.
---@return ... results Original callback results.
function M.with_runtime(callback)
	-- The optional native filesystem module can publish a global during startup.
	local original_lfs = rawget(_G, "lfs")
	local values = table.pack(pcall(helpers.with_stub_scope, OWNERS, function()
		local fixture = ProvenanceFixture.load_keystats()
		local engine, hs = fixture.keystats, fixture.hs
		local driver = helpers.driver_root():gsub("/$", "")
		local native, tracker, control
		local obs = { stages = {}, tracker_receipts = {}, native_queries = {} }
		local function run()
			obs.logs, obs.caffeinate = {}, { created = 0, stopped = 0 }
			local initial_logger = assert(package.loaded["core.logger.engine.logger"])
			for _, level in ipairs({ "error", "warn" }) do
				initial_logger[level] = function(_, format, ...)
					local row = { kind = "fixture_diagnostic", level = level, message = string.format(format, ...) }
					obs.logs[#obs.logs + 1] = row
				end
			end
			-- The provenance fixture does not start sensors for its ordinary consumers.
			-- A full engine startup must provide the native caffeinate watcher self receipt.
			hs.caffeinate = { watcher = { new = function(callback)
				obs.caffeinate.created = obs.caffeinate.created + 1
				local watcher = { active = false, callback = callback }
				function watcher:start() self.active = true; return self end
				function watcher:stop()
					self.active = false
					obs.caffeinate.stopped = obs.caffeinate.stopped + 1
					return self
				end
				return watcher
			end } }
			native = { name = "TextEdit", pid = 101, bundle = "com.apple.TextEdit", fault = nil, title = "Ordinary fixture document" }
			obs.window_reads, obs.ui_created, obs.ui_stopped, obs.ui_live = 0, 0, 0, 0
			obs.focused_window_reads, obs.fullscreen_reads, obs.document_reads = 0, 0, 0
			obs.context_rows = {}
			local ui_watchers = {}
			local function ui_watcher(kind, callback)
				local watcher = { active = false, kind = kind, callback = callback }
				obs.ui_created = obs.ui_created + 1
				function watcher:start(events) self.events = events; self.active = true; obs.ui_live = obs.ui_live + 1; return self end
				function watcher:stop() if self.active then obs.ui_stopped = obs.ui_stopped + 1; obs.ui_live = obs.ui_live - 1 end; self.active = false; return self end
				ui_watchers[kind] = watcher
				return watcher
			end
			local manager = assert(package.loaded["metrics.engine.journal.log_manager"])
			obs.modifier_presses = 0
			manager.log_modifier_press = function() obs.modifier_presses = obs.modifier_presses + 1 end
			manager.log_modifier_hold = function() end
			manager.append_log = function(row) obs.context_rows[#obs.context_rows + 1] = row; return true end
			local native_mono = 10000000000
			hs.timer.absoluteTime = function() return native_mono end
			local field = { attributeValue = function(_, key)
				if key == "AXRole" then return "AXTextField" end
				if key == "AXSubrole" then return "AXTextField" end
				if key == "AXValue" then return "" end
			end }
			local app = {
				newWatcher = function(_, callback) return ui_watcher("focus", callback) end,
				name = function()
					obs.native_queries[#obs.native_queries + 1] = "name"
					if native.fault == "throw-name" then error("controlled native application name refusal") end
					if native.fault == "nil-name" then return nil end
					if native.fault == "empty-name" then return "" end
					return native.name
				end,
				pid = function()
					if native.fault == "throw-pid" then error("controlled native PID refusal") end
					if native.fault == "nil-pid" then return nil end
					return native.pid
				end,
				bundleID = function()
					if native.fault == "throw-bundle" then error("controlled native bundle refusal") end
					if native.no_bundle then return nil end
					return native.bundle
				end,
				path = function()
					if native.fault == "throw-path" then error("controlled native path refusal") end
					if native.no_path then return nil end
					return "/Applications/" .. native.name .. ".app"
				end,
			}
			hs.application.frontmostApplication = function()
				obs.native_queries[#obs.native_queries + 1] = "frontmost"
				if native.on_frontmost then native.on_frontmost() end
				if native.fault == "throw-frontmost" then error("controlled native workspace refusal") end
				if native.fault == "nil-frontmost" then return nil end
				return app
			end
			local window = {
				title = function()
					obs.window_reads = obs.window_reads + 1
					if native.title_fault == "throw" then error("controlled native title refusal") end
					if native.title_fault == "nil" then return nil end
					if native.title_fault == "number" then return 123 end
					if native.title_fault == "table" then return {} end
					return native.title
				end,
				isFullScreen = function()
					obs.fullscreen_reads = obs.fullscreen_reads + 1
					if native.refuse_rich_metadata then error("coarse resume must not read fullscreen") end
					return true
				end,
				application = function() return app end, id = function() return 77 end,
				newWatcher = function(_, callback) return ui_watcher("title", callback) end,
			}
			hs.window.focusedWindow = function()
				obs.focused_window_reads = obs.focused_window_reads + 1
				if native.window_fault == "throw" then error("controlled native focused-window refusal") end
				if native.no_window then return nil end
				return window
			end
			hs.window.filter = { new = function() error("Window enumeration is not admitted", 0) end }
			hs.axuielement.windowElement = function()
				obs.document_reads = obs.document_reads + 1
				if native.refuse_rich_metadata then error("coarse resume must not read document metadata") end
				return { attributeValue = function(_, key)
					if key == "AXDocument" then return "file:///tmp/fixture-original-document.txt" end
				end }
			end
			hs.axuielement.applicationElement = function()
				return { attributeValue = function(_, key) if key == "AXFocusedUIElement" then return field end end }
			end
			hs.axuielement.applicationElementForPID = hs.axuielement.applicationElement
			obs.ax_started, obs.ax_stopped = 0, 0
			hs.axuielement.observer = { new = function()
				return { addWatcher = function(self) return self end, removeWatcher = function(self) return self end,
					callback = function(self, callback) self.observer_callback = callback; return self end,
					start = function(self) obs.ax_started = obs.ax_started + 1; return self end,
					stop = function(self) obs.ax_stopped = obs.ax_stopped + 1; return self end }
			end }
			package.loaded["platform.focus.secure_field_detector"] = nil
			local tracker_path = driver .. "/metrics/engine/context_tracker.lua"
			tracker = assert(loadfile(tracker_path))()
			local tracker_port = assert(package.loaded["metrics.engine.context_tracker"])
			local original_tracker_init = assert(tracker_port.init)
			local actual_tracker_init_arguments
			tracker_port.init = function(...)
				local result = table.pack(original_tracker_init(...))
				if result[1] ~= true then return table.unpack(result, 1, result.n) end
				actual_tracker_init_arguments = table.pack(...)
				return tracker.init(...)
			end
			tracker_port.app_watcher_cb = tracker.app_watcher_cb
			tracker_port.update_private_status = tracker.update_private_status
			tracker_port.update_ax_observer = tracker.update_ax_observer
			tracker_port.resync_context = function(...)
				local receipt = table.pack(pcall(tracker.resync_context, ...))
				obs.tracker_receipts[#obs.tracker_receipts + 1] = { call_ok = receipt[1], result = receipt[2], detail = not receipt[1] and tostring(receipt[2]) or nil }
				if not receipt[1] then error(receipt[2], 0) end
				if native.after_resync == "false" then return false end
				if native.after_resync == "throw" then error("controlled delegated post-refresh refusal") end
				return table.unpack(receipt, 2, receipt.n)
			end
			local activation_callback
			package.loaded["core.process.adapters.lifecycle"].onAppActivate = function(callback)
				activation_callback = callback
				return true
			end
			local notices = {}
			package.loaded["core.ui.engine.notifications"] = { notify = function(message) notices[#notices + 1] = message end }
			package.loaded["gestures.engine.engine"] = {}
			package.loaded["gestures.engine.actions"] = { SG_NAMES = {}, get_label = function(value) return value end }
			package.loaded["platform.input.key_state"] = {}
			package.loaded["keyboard.engine.layers.script_chord_catalogue"] = {}
			local function yes() return true end
			for _, name in ipairs({ "ai.engine.api.mlx", "ai.engine.api.ollama", "ai.engine.api.remote", "ai.engine.local_servers.warmup_controller" }) do
				-- retry_deferred_warmup: a restored remote API entry replays the deferred warmup.
				package.loaded[name] = { pause_warmup = yes, resume_warmup = yes, stop_warmup = yes, stop = yes,
					retry_deferred_warmup = yes }
			end
			local remote = package.loaded["ai.engine.api.remote"]
			local remote_entries, remote_active = {}, nil
			remote.set_entries = function(entries) remote_entries = entries end
			remote.get_entries = function() return remote_entries end
			remote.set_active_entry_id = function(id) remote_active = id end
			remote.get_active_entry_id = function() return remote_active end
			remote.prewarm_active_entry_decrypt = function() return true end
			for _, name in ipairs({ "metrics.ui.wpm.menubar", "metrics.ui.wpm.widget" }) do package.loaded[name] = { is_running = function() return false end } end
			package.loaded["keyboard.engine.runtime.onboarding"] = { stop = yes }
			package.loaded["core.ui.ui.tooltip"] = { hide_forced = yes }
			local control_path = driver .. "/shortcuts/engine/script_control.lua"
			control = assert(loadfile(control_path))()
			package.loaded["shortcuts.engine.script_control"] = control
			package.loaded["metrics.engine"] = engine
			local keymap = { pause_processing = yes, resume_processing = yes, reset_predictions_for_pause = yes }
			local shortcuts = { is_bindings_started = function() return false end,
				has_bindings_pause_debt = function() return false end, pause_bindings = yes, release_bindings_pause_claim = yes }
			local gestures = { is_enabled = function() return false end, suspend = yes, resume = yes }
			assert(control.start(keymap, shortcuts, gestures, nil) == true, "Real script-control tap/watchdog startup must commit")
			local keyboard_hook = assert(package.loaded["platform.input.keyboard_hook"])
			keyboard_hook.start = function(options) obs.handle_key = options.onEvent; return true end
			assert(fixture.start(control) == true)
			local function upvalue(fn, wanted)
				for index = 1, 100 do
					local name, value = debug.getupvalue(fn, index)
					if name == wanted then return value end
					if name == nil then break end
				end
				error("Required owned observation is unavailable: " .. wanted)
			end
			assert(actual_tracker_init_arguments and actual_tracker_init_arguments.n == 4)
			assert(rawequal(actual_tracker_init_arguments[1], fixture.state)
				and rawequal(actual_tracker_init_arguments[2], package.loaded["metrics.engine.journal.log_manager"])
				and type(actual_tracker_init_arguments[3]) == "function"
				and type(actual_tracker_init_arguments[4]) == "function",
				"The actual engine init boundary must supply the exact context/modifier owners")
			engine.set_secure_field_filter_enabled(true)
			engine.set_private_filter_enabled(true)
			assert(tracker.capture_frontmost_app() == true)
			assert(engine.may_persist() == true and fixture.state.is_secure_field == false)
			assert(type(activation_callback) == "function")
			local function pump_until(predicate)
				for _ = 1, 500 do
					if predicate() then return end
					native_mono = native_mono + 1000000
					local timers = {}; for index, timer in ipairs(hs.timer.__timers) do timers[index] = timer end
					for _, timer in ipairs(timers) do
						if timer.running and timer.delay <= 1 then timer:fire() end
					end
				end
				assert(predicate(), "The real pause/resume transaction did not reach its settled boundary")
			end
			local function record(label)
				local allowed = engine.may_persist()
				local context_guard = upvalue(engine.context_allows_logging, "_modifier_context_pending")
				local auth_guard = upvalue(engine.context_allows_logging, "_system_auth_modifier_settlement_pending")
				local row = { label = label, paused = control.is_paused(), admission_open = fixture.synthetic_input.admission_open(),
				may_persist = allowed, secure = fixture.state.is_secure_field, active_app_name = fixture.state.active_app_name,
				foreground_refresh_pending = fixture.state.foreground_refresh_pending, modifier_context_pending = context_guard, auth_modifier_pending = auth_guard, emitted_snapshots = #fixture.flushes,
					private = fixture.state.is_private_window, title_reads = obs.window_reads, ui_live = obs.ui_live }
				obs.stages[#obs.stages + 1] = row
				return row
			end
			local function sink()
				local before = #fixture.flushes
				local accepted = engine.notify_synthetic("probe", "hotstring", 0)
				fixture.drain()
				return accepted == true, #fixture.flushes - before
			end
			local runtime = { engine = engine, tracker = tracker, control = control,
				state = fixture.state, native = native, observation = obs, sink = sink,
				record = record, app = app, hs = hs, tracker_port = tracker_port }
			function runtime.modifier_press()
				local event = hs.eventtap.event.newKeyEvent({ "cmd" }, 55, true)
				event.getType = function() return hs.eventtap.event.types.flagsChanged end
				event.getKeyCode = function() return 55 end
				event.getFlags = function() return { cmd = true } end
				event.getCharacters = function() return "" end
				assert(type(obs.handle_key) == "function")
				obs.handle_key(event)
				assert(type(fixture.state.modifier_down_at[55]) == "number" and obs.modifier_presses == 1)
				return fixture.state.modifier_down_at[55]
			end
			function runtime.pause()
				assert(control.pause_all() == true)
				pump_until(function() return control.is_paused() == true end)
				local paused = record("paused")
				assert(not paused.may_persist and not paused.admission_open)
				local accepted, count = sink(); assert(not accepted and count == 0)
			end
			function runtime.resume()
				assert(control.resume_all() == true)
				pump_until(function() return control.is_paused() == false end)
				local resumed = record("resumed")
				assert(resumed.admission_open and resumed.modifier_context_pending == false
					and resumed.auth_modifier_pending == false)
				return resumed
			end
			function runtime.activate()
				activation_callback(native.name, app)
			end
			function runtime.title_event(title)
				native.title = title
				local watcher = assert(ui_watchers.title)
				assert(watcher.active and type(watcher.events) == "table")
				watcher.callback()
			end
			function runtime.foreground(name, bundle)
				native.name, native.pid, native.bundle = name, 202, bundle
			end
			local accepted, count = sink()
			assert(accepted and count == 1, "The initial real public sink must commit")
			return callback(runtime)
		end
		local outcome = table.pack(xpcall(run, debug.traceback))
		local control_ok, control_result = pcall(function() return control == nil or control.stop() end)
		local engine_ok, engine_result = pcall(engine.stop)
		local stopped_control = control_ok and control_result == true
		local stopped_engine = engine_ok and engine_result == true
		if not outcome[1] then
			local details = { tostring(outcome[2]) }
			for _, row in ipairs(obs.logs or {}) do
				details[#details + 1] = tostring(row.level) .. ": " .. tostring(row.message)
			end
			error(table.concat(details, "\n"), 0)
		end
		assert(stopped_control and stopped_engine, "Both exact public runtimes must retire")
		assert(obs.caffeinate.created == 1 and obs.caffeinate.stopped == 1)
		assert(obs.ui_live == 0 and obs.ui_created == obs.ui_stopped, "Both exact browser watcher owners must retire")
		assert(obs.ax_started == obs.ax_stopped, "Every acquired AX observer must retire")
		obs.owned_runtime_stopped = true
		return table.unpack(outcome, 2, outcome.n)
	end))
	rawset(_G, "lfs", original_lfs)
	if not values[1] then error(values[2], 0) end
	return table.unpack(values, 2, values.n)
end

return M
