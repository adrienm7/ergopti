--- tests/unit/metrics/engine/lifecycle/test_eventtap_persistence_deferred.lua

--- ==============================================================================
--- MODULE: Eventtap-safe keystats persistence
--- DESCRIPTION:
--- Drives the real keystats callback and real LogManager outbox while native
--- persistence boundaries remain observable in memory. It proves every tap-facing
--- branch returns before synthetic expansion, WPM conversion, JSONL append, file
--- write, or foreground-application lookup, then verifies strict FIFO delivery.
---
--- ROOT CAUSE ENCODED:
--- LogManager.append_log() used to drain an empty FIFO synchronously and
--- flush_buffer() converted its detached snapshot before returning. Modifier and
--- shortcut branches also queried the native application object in the callback.
--- A successful disk write raised no warning, so the tap could exceed its native
--- timeout without any Lua failure or file-log evidence.
--- ==============================================================================

local helpers = require("tests.helpers")

local KEYCODE_A = 0
local KEYCODE_ENTER = 36
local KEYCODE_TAB = 48
local KEYCODE_M = 46
local KEYCODE_P = 35
local KEYCODE_V = 9
local KEYCODE_SPACE = 49
local KEYCODE_BACKSPACE = 51
local KEYCODE_ESCAPE = 53
local KEYCODE_CAPS_LOCK = 57
local KEYCODE_F1 = 122
local KEYCODE_LEFT = 123
local KEYCODE_LEFT_COMMAND = 55
local RowFormat = require("metrics.engine.journal.row_format")
local BUFFER_EVENT_CAP = RowFormat.MAX_EVENTS

local RESET_MODULES = {
	"diagnostics.adapters.event_provenance", "core.fs.adapters.file_system",
	"layouts.adapters.input_source_broker", "platform.input.keyboard_hook",
	"core.process.adapters.lifecycle", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "hs", "hs.fs", "hs.json", "hs.sqlite3",
	"hs.timer", "settings.engine.paths", "core.ui.engine.dialog_util", "core.i18n.engine.i18n",
	"core.logger.engine.logger", "menu.engine.manifest_reader", "core.timing.engine.timings",
	"metrics.engine.metrics", "metrics.engine", "metrics.engine.aggregator.aggregator",
	"metrics.engine.context_tracker", "metrics.engine.reader.export",
	"metrics.engine.init", "metrics.adapters.kc_bridge",
	"core.fs.adapters.ledger_append", "metrics.engine.journal.log_manager", "metrics.engine.journal.rotation",
	"metrics.engine.journal.sqlite_writer", "metrics.engine.journal.timestamp",
	"metrics.engine.system.watchers", "hotstrings.engine.expander", "tests.stubs.hs",
	"metrics.ui.metrics_typing",
}


--- Creates a native-shaped lifecycle handle.
--- @return table watcher
local function lifecycle_handle()
	local handle = { _running = false }
	function handle:start()
		self._running = true
		return self
	end
	function handle:stop()
		self._running = false
		return self
	end
	function handle:running()
		return self._running
	end
	return handle
end


--- Captures every package/global slot replaced by one fixture.
--- @return function restore
local function capture_runtime()
	local saved_hs = _G.hs
	local saved_packages = {}
	for _, name in ipairs(RESET_MODULES) do saved_packages[name] = package.loaded[name] end
	return function()
		_G.hs = saved_hs
		for _, name in ipairs(RESET_MODULES) do
			package.loaded[name] = saved_packages[name]
		end
	end
end


--- Loads the real keystats and LogManager against observable native boundaries.
--- @param options table|nil Fixture options.
--- @return table fixture
local function load_fixture(options)
	options = options or {}
	local restore_runtime = capture_runtime()
	for _, name in ipairs(RESET_MODULES) do package.loaded[name] = nil end

	local callback_active = false
	local handle_key = nil
	local hook_event_types = nil
	local core_state = nil
	local wall_time = options.wall_time or 1
	local paused = false
	local sink_failures = options.sink_failures or 0
	local counters = {
		rotation = 0,
		json = 0,
		write = 0,
		wpm = 0,
		frontmost = 0,
		synthetic_chars = 0,
		inside_rotation = 0,
		inside_json = 0,
		inside_write = 0,
		inside_wpm = 0,
		inside_frontmost = 0,
		inside_synthetic_chars = 0,
	}
	local appended = {}

	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["metrics.engine.journal.rotation"] = require("tests.support.keystats.journal_batch_stub").complete({
		init = function() return true end,
		is_initialized = function() return true end,
		append_log = function(entry)
			entry.timestamp = entry.timestamp
				or require("metrics.engine.journal.timestamp").now_ts()
			counters.rotation = counters.rotation + 1
			counters.json = counters.json + 1
			counters.write = counters.write + 1
			if callback_active then
				counters.inside_rotation = counters.inside_rotation + 1
				counters.inside_json = counters.inside_json + 1
				counters.inside_write = counters.inside_write + 1
			end
			if sink_failures > 0 then
				sink_failures = sink_failures - 1
				return false
			end
			appended[#appended + 1] = entry
			return true
		end,
		read_new_entries = function() return {}, 0, "eof" end,
		get_offset = function() return 0 end,
		get_date = function() return "2026-08-20" end,
		set_offset = function() end,
		rollover = function() return true end,
	})
	package.loaded["metrics.engine.journal.sqlite_writer"] = {
		init = function() return true end,
		open_db = function() return true end,
		close_db = function() return true end,
		get_db = function() return nil end,
		build_inserts = function() return {} end,
		get_next_event_id = function() return 0 end,
		set_next_event_id = function() end,
		persist_next_event_id = function() end,
	}
	package.loaded["metrics.engine.aggregator.aggregator"] = {
		init = function() end,
		get_ngram_ctx = function() return {} end,
		set_ngram_ctx = function() end,
		reset_ngram_ctx = function() end,
	}
	package.loaded["metrics.engine.reader.export"] = {
		init = function() end,
		sync_foreign_data_sql = function() return {} end,
		get_native_app_category = function() return "other" end,
		get_device_short_id = function() return "test" end,
		get_sqlite_path = function() return nil end,
		get_db_rev = function() return 0 end,
	}
	package.loaded["metrics.engine.metrics"] = {
		compute_wpm_from_events = function()
			counters.wpm = counters.wpm + 1
			if callback_active then counters.inside_wpm = counters.inside_wpm + 1 end
			return 0
		end,
	}

	package.loaded["metrics.engine.context_tracker"] = {
		init = function(state)
			core_state = state
			return true
		end,
		capture_frontmost_app = function()
			core_state.active_app_name = "Cached Editor"
			core_state.active_win_title = "Cached Document"
			core_state.is_secure_field = false
			return true
		end,
		app_watcher_cb = function() end,
		update_private_status = function() end,
		update_ax_observer = function() end,
	}
	package.loaded["metrics.adapters.kc_bridge"] = {
		init = function() return true end,
		set_log_manager = function() return true end,
		start = function() return true end,
		stop = function() return true end,
		is_running = function() return true end,
		is_ke_managed_output_kc = function() return false end,
	}
	package.loaded["metrics.engine.system.watchers"] = {
		init = function() return true end,
		init_hardware_watchers = function() return true end,
		stop_hardware_watchers = function() return true end,
		is_running = function() return true end,
		check_idle = function() end,
		perform_maintenance = function() end,
		caffeinate_cb = function() end,
	}
	package.loaded["core.process.adapters.lifecycle"] = {
		onAppActivate = function() return true end,
		start = function() return true end,
		stop = function() return true end,
	}
	package.loaded["platform.input.keyboard_hook"] = {
		start = function(config)
			handle_key = config and config.onEvent
			hook_event_types = config and config.eventTypes
			return type(handle_key) == "function"
		end,
		stop = function() return true end,
		isRunning = function() return true end,
	}
	package.loaded["layouts.adapters.input_source_broker"] = {
		subscribe = function() return true end,
		unsubscribe = function() return true end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		STATUS_FOREIGN = "foreign",
		current_action_epoch = function() return "epoch-1", 0 end,
		claim_physical_fence = function() return nil end,
		register_action_listener = function() return true end,
		unregister_action_listener = function() return true end,
	}
	package.loaded["diagnostics.adapters.event_provenance"] = {
		STATUS_OWNED = "owned",
		STATUS_FOREIGN = "foreign",
		STATUS_UNREADABLE = "unreadable",
		classify_with_fence = function() return nil, "foreign", nil end,
	}
	package.loaded["hotstrings.engine.expander"] = { get_shift_side = function() return options.shift_side or "none" end }
	package.loaded["menu.engine.manifest_reader"] = { default_for = function(path) return path:find("_minutes", 1, true) and 0 or true end }
	package.loaded["settings.engine.paths"] = {
		get_config_dir = function() return "/tmp/ergopti_eventtap_deferred" end,
		metrics_dir = function() return "/tmp/ergopti_eventtap_deferred/metrics" end,
		metrics_cache_dir = function() return "/tmp/ergopti_eventtap_deferred/cache" end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.ui.engine.dialog_util"] = { alert = function() end }
	package.loaded["core.timing.engine.timings"] = {
		ms = function(_section, key)
			local values = {
				micro_idle_timeout_ms = 30000,
				session_timeout_ms = 300000,
				wpm_window_ms = 15000,
				wpm_min_duration_ms = 2000,
				idle_check_interval_ms = 1000,
				maintenance_interval_ms = 1000,
				max_keystroke_delay_ms = 5000,
			}
			return values[key] or 1000
		end,
		sec = function() return 1 end,
	}

	local timers = {}
	local now_ns = 1000000000
	local function new_timer(delay, callback)
		local timer = lifecycle_handle()
		timer.delay = delay
		timer.callback = callback
		function timer:fire()
			if not self._running then return false end
			self.callback()
			return true
		end
		timers[#timers + 1] = timer
		return timer
	end
	local timer_stub = {
		new = new_timer,
		doAfter = function(delay, callback) return new_timer(delay, callback):start() end,
		doEvery = function(delay, callback) return new_timer(delay, callback):start() end,
		absoluteTime = function()
			now_ns = now_ns + 1000000
			return now_ns
		end,
		secondsSinceEpoch = function() return wall_time end,
		delayed = {
			new = function(_delay, callback)
				local timer = lifecycle_handle()
				timer.callback = callback
				return timer
			end,
		},
	}
	local hs_overrides = {
		timer = timer_stub,
		application = {
			watcher = { activated = 1 },
			frontmostApplication = function()
				counters.frontmost = counters.frontmost + 1
				if callback_active then
					counters.inside_frontmost = counters.inside_frontmost + 1
				end
				return { title = function() return "Native Editor" end }
			end,
		},
		caffeinate = { watcher = { new = lifecycle_handle } },
		keycodes = { currentLayout = function() return "ABC" end, map = {} },
		fs = {
			attributes = function() return {} end,
			dir = function() return function() return nil end end,
		},
		execute = function() return "" end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		-- This non-IO scenario begins with an existing user metrics ignore.
		path_status = function(path)
			assert(path:sub(-#"/.gitignore") == "/.gitignore", "unexpected metadata inspection")
			return "present"
		end,
		write = function() return true end,
		create_if_absent = function() return true, "created" end,
		read = function() return nil end,
		read_with_status = function() return nil, "absent" end,
	}

	require("tests.support.keystats.absent_ledger_file_system").model_initial_header(
		package.loaded["core.fs.adapters.file_system"], true)
	local keystats = helpers.load_with_stubs("metrics.engine.init", hs_overrides)
	local script_control = { is_paused = function() return paused end }
	local timers_before_start = #timers
	helpers.assert_true(keystats.start(script_control),
		"the eventtap persistence fixture must start every required owner")
	for index = timers_before_start + 1, #timers do
		local timer = timers[index]
		if timer.delay == 0 and timer:running() then timer:fire() end
		timer.of_the_run = true
	end
	helpers.assert_type(handle_key, "function")
	helpers.assert_not_nil(core_state)
	helpers.assert_eq(core_state.is_secure_field, false,
		"the foreground bootstrap must publish a loggable cached context")

	local original_recorded_char = keystats.recorded_char
	keystats.recorded_char = function(...)
		counters.synthetic_chars = counters.synthetic_chars + 1
		if callback_active then
			counters.inside_synthetic_chars = counters.inside_synthetic_chars + 1
		end
		return original_recorded_char(...)
	end

	local fixture = {
		keystats = keystats,
		state = core_state,
		counters = counters,
		appended = appended,
		hs = require("hs"),
		hook_event_types = hook_event_types,
		set_paused = function(value) paused = value end,
		set_wall_time = function(value) wall_time = value end,
		-- Moves the monotonic clock, as a silence between two keystrokes does.
		advance_ms = function(ms) now_ns = now_ns + ms * 1000000 end,
	}
	function fixture.dispatch(event)
		callback_active = true
		local ok, consume, returned = xpcall(handle_key, debug.traceback, event)
		callback_active = false
		if not ok then error(consume, 0) end
		return consume, returned
	end
	function fixture.from_tap(callback)
		callback_active = true
		local ok, result_or_err = xpcall(callback, debug.traceback)
		callback_active = false
		if not ok then error(result_or_err, 0) end
		return result_or_err
	end
	function fixture.fire_next_deferred()
		for _, timer in ipairs(timers) do
			-- The timers of the run repeat: only what a key asked for is deferred.
			if not timer.of_the_run and timer:running() and timer.delay <= 1 then return timer:fire() end
		end
		return false
	end
	function fixture.cleanup()
		pcall(keystats.stop)
		restore_runtime()
	end
	return fixture
end


--- Runs one fixture with exact runtime restoration after assertion failures.
--- @param options table|nil Fixture options.
--- @param body function Assertion body.
local function with_fixture(options, body)
	local fixture = load_fixture(options)
	local ok, err = xpcall(body, debug.traceback, fixture)
	fixture.cleanup()
	if not ok then error(err, 0) end
end


--- Builds one minimal physical event for the real callback.
--- @param fixture table Active fixture.
--- @param event_type number Native event type.
--- @param keycode number Key code.
--- @param chars string|nil Composed characters.
--- @param flags table|nil Modifier flags.
--- @return table event
local function physical_event(fixture, event_type, keycode, chars, flags)
	return {
		getType = function() return event_type end,
		getKeyCode = function() return keycode end,
		getCharacters = function() return chars or "" end,
		getFlags = function() return flags or {} end,
		getProperty = function() return 0 end,
	}
end


--- Returns all entries whose type matches the requested value.
--- @param entries table Persisted entries.
--- @param event_type string Event type.
--- @return table matches
local function entries_of_type(entries, event_type)
	local matches = {}
	for _, entry in ipairs(entries) do
		if entry.type == event_type then matches[#matches + 1] = entry end
	end
	return matches
end


helpers.describe("keystats persistence stays outside eventtaps", function()
	helpers.it("records only the shared compact metadata, whatever the modifiers (ledger-row-format)", function()
		with_fixture({ shift_side = "left" }, function(fixture)
			local types = fixture.hs.eventtap.event.types
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a", {}))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "A", { shift = true }))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "A", { capslock = true }))
			helpers.assert_eq(#fixture.state.buffer_events, 3)
			for index, event in ipairs(fixture.state.buffer_events) do
				helpers.assert_eq(table.concat(RowFormat.unknown_meta_keys(event[3]), ","), "",
					"keystroke " .. index .. " must hold no key outside the shared schema")
				helpers.assert_eq(event[3].s, nil, "a typed keystroke carries no false synthetic flag")
			end
		end)
	end)
	helpers.it("bins a deferred midnight tail by its first keystroke", function()
		local before_midnight = os.time({
			year = 2026, month = 8, day = 27, hour = 23, min = 59, sec = 50,
		}) + 0.250
		with_fixture({ wall_time = before_midnight }, function(fixture)
			local types = fixture.hs.eventtap.event.types
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			-- A key after midnight would open its own row (ledger-row-date)
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_ENTER, "\n"))
			fixture.set_wall_time(before_midnight + 20)
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_ENTER, "\n"))
			fixture.set_wall_time(before_midnight + 30)
			helpers.assert_true(fixture.fire_next_deferred())

			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 2)
			helpers.assert_eq(typing[1].timestamp:sub(1, 10),
				os.date("%Y-%m-%d", math.floor(before_midnight)),
				"the drain must preserve the first keystroke's day")
			helpers.assert_eq(typing[2].timestamp:sub(1, 10),
				os.date("%Y-%m-%d", math.floor(before_midnight + 20)),
				"the next typing run must capture the new day independently")
			helpers.assert_true(typing[1].timestamp:sub(1, 10)
				~= typing[2].timestamp:sub(1, 10),
				"the test clock must cross midnight between typing runs")
		end)
	end)

	helpers.it("does not retain or persist the unused per-key hold-time pipeline", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			helpers.assert_eq(fixture.state.pending_keyup, nil,
				"dead key-up state must not survive in the live keystats owner")
			helpers.assert_type(fixture.hook_event_types, "table")
			helpers.assert_true(#fixture.hook_event_types > 0,
				"the real keystats must request at least one native event type")
			for _, event_type in ipairs(fixture.hook_event_types) do
				helpers.assert_true(event_type ~= types.keyUp,
					"the native hook must not subscribe to key-up events with no consumer")
			end

			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			fixture.dispatch(physical_event(fixture, types.keyUp, KEYCODE_A, "a"))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_ENTER, "\n"))
			helpers.assert_true(fixture.fire_next_deferred())

			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 1)
			helpers.assert_eq(typing[1].events[1][3].h, nil,
				"persisted events must not carry a permanently unread hold-time field")
		end)
	end)

	helpers.it("detaches a stuck-key run at the bounded event watermark", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			for _ = 1, BUFFER_EVENT_CAP * 2 + 1 do
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			end

			helpers.assert_eq(#fixture.state.buffer_events, 1,
				"two full runs must detach instead of growing the live event table")
			helpers.assert_eq(#fixture.state.rich_chunks, 1,
				"rich chunks must detach at the same watermark as raw events")
			helpers.assert_eq(fixture.counters.rotation, 0,
				"watermark detachment must remain O(1) inside the eventtap")

			helpers.assert_true(fixture.fire_next_deferred(),
				"each detached run must be owned by the deferred persistence queue")
			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 2)
			for index, entry in ipairs(typing) do
				helpers.assert_eq(#entry.events, BUFFER_EVENT_CAP,
					"detached typing row " .. index .. " must stop at the event cap")
				helpers.assert_eq(#entry.text, BUFFER_EVENT_CAP)
				helpers.assert_eq(#entry.rich_text, BUFFER_EVENT_CAP)
			end
		end)
	end)

	helpers.it("applies the watermark to non-text and composed event siblings", function()
		for _, case in ipairs({
			{ label = "backspace", keycode = KEYCODE_BACKSPACE, chars = "\127", marker = "[BS]" },
			{ label = "caps lock", keycode = KEYCODE_CAPS_LOCK, chars = "", marker = "[CAPS]" },
		}) do
			with_fixture({}, function(fixture)
				local types = fixture.hs.eventtap.event.types
				for _ = 1, BUFFER_EVENT_CAP + 1 do
					fixture.dispatch(physical_event(
						fixture, types.keyDown, case.keycode, case.chars))
				end
				helpers.assert_eq(#fixture.state.buffer_events, 1,
					case.label .. " repeats must detach at the shared watermark")
				helpers.assert_true(fixture.fire_next_deferred())
				local typing = entries_of_type(fixture.appended, "typing")
				helpers.assert_eq(#typing, 1)
				helpers.assert_eq(#typing[1].events, BUFFER_EVENT_CAP)
				helpers.assert_eq(typing[1].events[1][1], case.marker)
			end)
		end

		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			for _ = 1, BUFFER_EVENT_CAP - 1 do
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			end
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "éb"))
			helpers.assert_eq(#fixture.state.buffer_events, 1,
				"a multi-codepoint key must detach at the exact per-event boundary")
			helpers.assert_eq(fixture.state.buffer_events[1][1], "b")
			helpers.assert_true(fixture.fire_next_deferred())
			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 1)
			helpers.assert_eq(#typing[1].events, BUFFER_EVENT_CAP)
			helpers.assert_eq(typing[1].events[BUFFER_EVENT_CAP][1], "é")
		end)
	end)

	helpers.it("(typing-dashboard-single-owner) loads the canonical dashboard once from the keystats", function()
		local names = { "metrics.ui.metrics_typing", "metrics.ui.metrics_typing.init" }
		helpers.with_fresh_modules(names, function()
			local saved, loads, shown = {}, {}, 0
			for _, name in ipairs(names) do
				saved[name] = package.preload[name]
				package.loaded[name] = nil
				package.preload[name] = function()
					loads[#loads + 1] = name
					return { show = function() shown = shown + 1; return true end }
				end
			end
			local ok, err = xpcall(function()
				with_fixture({}, function(fixture)
					fixture.keystats.show_metrics()
					fixture.keystats.show_metrics()
					helpers.assert_eq(#loads, 1)
					helpers.assert_eq(loads[1], "metrics.ui.metrics_typing", "the keystats must share the menu and gesture runtime")
					helpers.assert_eq(shown, 2)
				end)
			end, debug.traceback)
			for _, name in ipairs(names) do package.preload[name] = saved[name] end
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("(typing-dashboard-single-owner) cuts the same rows whether the dashboard is open (ledger-row-format)", function()
		helpers.with_fresh_modules({ "metrics.ui.metrics_typing", "metrics.ui.metrics_typing.init" }, function()
			package.loaded["metrics.ui.metrics_typing.init"] = nil
			for _, open in ipairs({ false, true }) do
				with_fixture({}, function(fixture)
					package.loaded["metrics.ui.metrics_typing"] = { _wv = open and {} or nil }
					local types = fixture.hs.eventtap.event.types
					fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
					fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
					helpers.assert_eq(#fixture.state.buffer_events, 2,
						"an open dashboard must not cut a row a keystroke long")
				end)
			end
		end)
	end)

	helpers.it("opens a new row after a silence of the shared idle cut (ledger-row-format)", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			fixture.advance_ms(RowFormat.IDLE_CUT_MS - 50)
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			helpers.assert_eq(#fixture.state.buffer_events, 2, "a silence under the cut keeps the row")
			fixture.advance_ms(RowFormat.IDLE_CUT_MS)
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "b"))
			helpers.assert_eq(#fixture.state.buffer_events, 1, "the late key opens the next row")
			helpers.assert_eq(fixture.state.buffer_events[1][1], "b")
			helpers.assert_eq(fixture.state.buffer_text, "b", "the late key's text opens the next row too")
			helpers.assert_true(fixture.fire_next_deferred())
			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 1)
			helpers.assert_eq(#typing[1].events, 2)
			helpers.assert_eq(typing[1].text, "aa")
		end)
	end)

	helpers.it("dates a row by its first key and opens a new one at midnight (ledger-row-date)", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			local midnight = os.time({ year = 2026, month = 12, day = 22, hour = 0 })
			for _, key in ipairs({ { -0.5, "a" }, { -0.25, "b" }, { 0.25, "c" }, { 2, "d" } }) do
				fixture.set_wall_time(midnight + key[1])
				fixture.advance_ms(200)
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, key[2]))
			end
			fixture.set_wall_time(midnight + 60)
			package.loaded["metrics.engine.journal.log_manager"].flush_buffer()
			helpers.assert_true(fixture.fire_next_deferred())
			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 2, "no row counts keys of two days")
			helpers.assert_eq({ typing[1].text, typing[1].timestamp }, { "ab", "2026-12-21 23:59:59.500" })
			helpers.assert_eq({ typing[2].text, typing[2].timestamp }, { "cd", "2026-12-22 00:00:00.250" })
		end)
	end)

	helpers.it("preserves the next delay across every keystroke flush boundary", function()
		for _, boundary in ipairs({
			{ label = "tab", keycode = KEYCODE_TAB, chars = "\t" },
			{ label = "escape", keycode = KEYCODE_ESCAPE, chars = "\27" },
			{ label = "enter", keycode = KEYCODE_ENTER, chars = "\n" },
			{ label = "function key", keycode = KEYCODE_F1, chars = "" },
			{ label = "navigation", keycode = KEYCODE_LEFT, chars = "" },
		}) do
			with_fixture({}, function(fixture)
				local types = fixture.hs.eventtap.event.types
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
				fixture.dispatch(physical_event(
					fixture, types.keyDown, boundary.keycode, boundary.chars))
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
				fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_ENTER, "\n"))
				helpers.assert_true(fixture.fire_next_deferred())

				local typing = entries_of_type(fixture.appended, "typing")
				helpers.assert_eq(#typing, 2, boundary.label .. " must split two typing rows")
				helpers.assert_eq(typing[2].events[1][1], "a")
				helpers.assert_true(typing[2].events[1][2] > 0,
					boundary.label .. " must re-seed the next inter-key delay")
			end)
		end
	end)

	helpers.it("keeps a row open across spaces and punctuation (ledger-row-format)", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			for _, key in ipairs({ { KEYCODE_A, "a" }, { KEYCODE_SPACE, " " }, { KEYCODE_A, "." },
				{ KEYCODE_A, "b" }, { KEYCODE_ENTER, "\n" } }) do
				fixture.dispatch(physical_event(fixture, types.keyDown, key[1], key[2]))
			end
			helpers.assert_true(fixture.fire_next_deferred())
			local typing = entries_of_type(fixture.appended, "typing")
			helpers.assert_eq(#typing, 1, "only Enter closes the row")
			helpers.assert_eq(#typing[1].events, 5)
		end)
	end)

	helpers.it("defers every physical and acceptance branch in exact FIFO order", function()
		with_fixture({}, function(fixture)
			local types = fixture.hs.eventtap.event.types
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "a"))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_SPACE, " "))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "."))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_LEFT, ""))
			fixture.dispatch(physical_event(
				fixture, types.flagsChanged, KEYCODE_LEFT_COMMAND, "", { cmd = true }))
			fixture.dispatch(physical_event(
				fixture, types.flagsChanged, KEYCODE_LEFT_COMMAND, "", {}))
			fixture.dispatch(physical_event(
				fixture, types.keyDown, KEYCODE_V, "v", { cmd = true }))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_M, "m"))
			fixture.dispatch(physical_event(fixture, types.leftMouseDown, 0, ""))
			fixture.dispatch(physical_event(fixture, types.scrollWheel, 0, ""))
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_P, "p"))
			fixture.set_paused(true)
			fixture.dispatch(physical_event(fixture, types.keyDown, KEYCODE_A, "x"))
			fixture.set_paused(false)

			fixture.from_tap(function()
				fixture.keystats.notify_synthetic("é", "hotstring", 1, "case", "é", false)
				fixture.keystats.log_hotstring("teh", "the", "Clients secrets")
				fixture.keystats.notify_synthetic("go", "llm", 0, "remote", "go", false)
				fixture.keystats.log_llm_accepted(
					"go", nil, { "go", "gone" }, 1, 0, "")
			end)

			helpers.assert_eq(fixture.counters.rotation, 0)
			helpers.assert_eq(fixture.counters.json, 0)
			helpers.assert_eq(fixture.counters.write, 0)
			helpers.assert_eq(fixture.counters.wpm, 0)
			helpers.assert_eq(fixture.counters.frontmost, 0)
			helpers.assert_eq(fixture.counters.synthetic_chars, 0,
				"per-codepoint synthetic expansion must wait for the retained drain")
			for _, name in ipairs({
				"inside_rotation", "inside_json", "inside_write", "inside_wpm",
				"inside_frontmost", "inside_synthetic_chars",
			}) do
				helpers.assert_eq(fixture.counters[name], 0,
					name .. " must remain zero before every eventtap returns")
			end

			helpers.assert_true(fixture.fire_next_deferred(),
				"accepted keystats work must own a deferred drain")
			helpers.assert_true(#fixture.appended > 0)
			local families = {}
			for _, entry in ipairs(fixture.appended) do
				if entry.type == "hotstring" then families[#families + 1] = entry.h_type end
			end
			helpers.assert_eq(families, { "personal" }, "a group the user named is stored as their own (hotstring-ranking)")
			helpers.assert_true(fixture.counters.wpm > 0)
			helpers.assert_eq(fixture.counters.rotation, #fixture.appended)
			helpers.assert_eq(fixture.counters.json, #fixture.appended)
			helpers.assert_eq(fixture.counters.write, #fixture.appended)
			helpers.assert_eq(fixture.counters.synthetic_chars, 4,
				"one backspace and three inserted codepoints must be prepared once")

			local shortcuts = entries_of_type(fixture.appended, "shortcut")
			helpers.assert_eq(#shortcuts, 1)
			helpers.assert_eq(shortcuts[1].app, "Cached Editor")
			local modifiers = entries_of_type(fixture.appended, "system_event")
			helpers.assert_eq(modifiers[1].action, "modifier_press")
			helpers.assert_eq(modifiers[1].app, "Cached Editor")
			helpers.assert_eq(modifiers[2].action, "modifier_hold")
			helpers.assert_eq(modifiers[2].app, "Cached Editor")

			local hotstrings = entries_of_type(fixture.appended, "hotstring")
			local accepted = entries_of_type(fixture.appended, "llm_accepted")
			helpers.assert_eq(#hotstrings, 1)
			helpers.assert_eq(hotstrings[1].replacement, "the")
			helpers.assert_eq(#accepted, 1)
			helpers.assert_eq(accepted[1].prediction, "go")
			helpers.assert_true(
				entries_of_type(fixture.appended, "typing")[1].text:find("a ", 1, true) ~= nil,
				"the first physical run must stay ahead of every later action")
		end)
	end)

	helpers.it("prepares synthetic WPM once when the sink refuses and retries", function()
		with_fixture({ sink_failures = 1 }, function(fixture)
			fixture.state.recent_typing_eff = { 100, 200 }
			fixture.from_tap(function()
				fixture.keystats.notify_synthetic("éx", "llm", 1, "remote", "éx", false)
				fixture.keystats.log_llm_accepted("éx", nil, { "éx" }, 1, 1, "a")
			end)
			helpers.assert_eq(#fixture.state.recent_typing_eff, 2,
				"WPM mutation must not run in the originating eventtap")

			helpers.assert_true(fixture.fire_next_deferred())
			helpers.assert_eq(#fixture.appended, 0,
				"the refused FIFO head must remain unpublished")
			helpers.assert_eq(#fixture.state.recent_typing_eff, 3)
			helpers.assert_eq(fixture.counters.synthetic_chars, 3)

			helpers.assert_true(fixture.fire_next_deferred())
			helpers.assert_eq(#fixture.state.recent_typing_eff, 3,
				"retry must not replay synthetic WPM mutations")
			helpers.assert_eq(fixture.counters.synthetic_chars, 3,
				"retry must reuse the prepared synthetic record")
			helpers.assert_eq(#entries_of_type(fixture.appended, "typing"), 1)
			helpers.assert_eq(#entries_of_type(fixture.appended, "llm_accepted"), 1)
		end)
	end)
end)
