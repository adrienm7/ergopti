--- tests/support/ai/prediction_engine_runtime_fixture.lua

--- ==============================================================================
--- MODULE: Prediction Engine Runtime Test Support
--- DESCRIPTION:
--- Runs the real prediction engine, streaming handler, prompt builder and timer
--- scheduler against recorded boundaries: the native timers, the tooltip, the
--- backend dispatcher, the application filter and the logger. The settings,
--- info bar, dismiss, debounce and chain tests share it.
---
--- FEATURES & RATIONALE:
--- 1. Scoped: every module it replaces, and the global hs, are restored when the
---    test body returns or raises, so no fixture survives into another file.
--- 2. Native timers refuse on demand (start and stop separately), because the
---    ownership rules of the engine only show when the native layer misbehaves.
--- 3. The scheduler can be replaced through the engine's own port
---    (M.init's ports), to order deliveries the adapter itself never produces.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED_MODULES = {
	"ai.adapters.prediction_tooltip_port",
	"ai.engine",
	"ai.engine.api.common",
	"ai.engine.api.mlx",
	"ai.engine.api.ollama",
	"ai.engine.api.parser",
	"ai.engine.api.remote",
	"ai.engine.api.streaming_handler",
	"ai.engine.bridge",
	"ai.engine.local_servers.warmup_controller",
	"ai.engine.prediction.app_filter",
	"ai.engine.prediction.engine",
	"ai.engine.prediction.prompt_builder",
	"core.events.timer_scheduler",
	"core.logger.engine.logger",
	"core.ui.ui.tooltip",
	"hotstrings.engine.expander.utils",
	"menu.engine.manifest_reader",
	"metrics.engine",
	"shortcuts.engine.ai_actions",
	"shortcuts.engine.script_control",
}

local LOG_LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Builds the engine defaults of one world.
--- @param overrides table|nil Defaults a test changes.
--- @return table defaults
local function make_defaults(overrides)
	local defaults = {
		llm_enabled = true,
		llm_temperature = 0.1,
		llm_context_length = 4000,
		llm_min_words = 1,
		llm_max_words = 0,
		llm_num_predictions = 1,
		llm_pred_indent = 0,
		llm_val_modifiers = { "alt" },
		llm_nav_modifiers = { "ctrl" },
		llm_show_info_bar = true,
		llm_sequential_mode = false,
		llm_debounce = 0.3,
		llm_min_request_interval = 0,
		llm_auto_raise_temp = false,
		llm_streaming = true,
		llm_streaming_multi = false,
		llm_instant_on_word_end = false,
		llm_inline_autotype = false,
		llm_disable_url_bars = false,
		llm_disable_password_fields = false,
	}
	for key, value in pairs(overrides or {}) do defaults[key] = value end
	return defaults
end

--- Installs the native timer double.
--- @param world table
local function install_timers(world)
	_G.hs.timer.secondsSinceEpoch = function() return world.now end
	_G.hs.timer.new = function(delay, callback)
		local timer = { delay = delay, live = false, stops = 0 }
		--- Delivers the native callback, as the run loop does.
		function timer.fire() callback() end
		function timer:start()
			self.live = true
			if world.on_start then
				local hook = world.on_start
				world.on_start = nil
				hook(self)
			end
			if world.start_refused then return false end
			return self
		end
		function timer:stop()
			self.stops = self.stops + 1
			if world.stop_refused then return false end
			self.live = false
			return self
		end
		function timer:running()
			if world.on_running then
				local hook = world.on_running
				world.on_running = nil
				hook(self)
			end
			return self.live
		end
		world.timers[#world.timers + 1] = timer
		return timer
	end
end

--- Installs the recorded tooltip.
--- @param world table
local function install_tooltip(world)
	local tooltip = {
		get_current_index = function() return 1 end,
		has_visible_hotstring_rows = function() return world.hotstring_rows end,
		hide = function() return true end,
		hide_forced = function() return true end,
		hide_forced_silent = function()
			world.hides = world.hides + 1
			return true
		end,
		is_hotstring_visible = function() return false end,
		is_visible = function() return false end,
		make_diff_styled = function() return true end,
		mark_chain_complete = function() return true end,
		navigate = function() return true end,
		reset_llm_timer = function()
			world.dismiss_resets = world.dismiss_resets + 1
			return true
		end,
		set_chain_start = function() return true end,
		set_enter_validates = function() end,
		set_llm_timeout = function(seconds)
			world.dismiss_delays[#world.dismiss_delays + 1] = seconds
		end,
		set_navigate_callback = function() end,
		set_shared_hotstring_stack = function(enabled)
			world.shared_stacks[#world.shared_stacks + 1] = enabled
		end,
		show = function() return true end,
		show_loading = function() return true end,
		show_predictions = function(predictions, current_index, enabled, info_bar, shortcut, indent, navigation)
			world.shown[#world.shown + 1] = {
				predictions = predictions, current_index = current_index, enabled = enabled,
				info_bar = info_bar, shortcut = shortcut, indent = indent, navigation = navigation,
			}
			if world.on_show then world.on_show() end
			return true
		end,
		tint = function() return nil end,
	}
	package.loaded["core.ui.ui.tooltip"] = tooltip
	world.tooltip = tooltip
end

--- Installs the recorded backend dispatcher.
--- @param world table
--- @param options table
local function install_core(world, options)
	local core = {
		DEFAULT_STATE = make_defaults(options.defaults),
		cancel_streaming = function()
			world.cancels = world.cancels + 1
			return true
		end,
		fetch_llm_prediction = function(context, tail, model, temperature, max_tokens,
			count, on_success, on_fail, _sequential, forced, _request_id, _on_partial, profile)
			world.fetches[#world.fetches + 1] = {
				context = context, tail = tail, model = model, temperature = temperature,
				max_tokens = max_tokens, count = count, forced = forced, profile = profile,
				on_success = on_success, on_fail = on_fail,
			}
			return true
		end,
		find_profile = function(id) return (options.profiles or {})[id] end,
		get_active_profile = function() return { id = "menu", label = "Basic — Simple prediction" } end,
		get_backend = function() return world.backend end,
		get_current_model = function() return "backend-model" end,
		is_backend_ready = function() return true end,
		pause_deferred_profile_warmup = function() return true end,
		request_settings = function() return { backend = world.backend, model = "backend-model" } end,
		set_llm_model_mlx = function() return true end,
		set_llm_model_ollama = function() return true end,
		set_llm_streaming = function() end,
		set_runtime_llm_enabled = function() return true end,
	}
	package.loaded["ai.engine"] = core
	world.core = core
end

--- Installs the logger that keeps every formatted line with its level.
--- @param world table
local function install_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LOG_LEVELS) do
		logger[level] = function(_, message, ...)
			world.logs[#world.logs + 1] = { level = level, text = string.format(message, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- Builds a scheduler port whose deliveries and settlements the test orders.
--- Its handles carry `timer`, the field the engine reads as "still native".
--- @return table port { after, cancel, onSettled, handles }
function M.manual_scheduler()
	local port = { handles = {}, cancels = 0 }
	function port.after(delay, callback)
		local handle = { timer = {}, delay = delay, fire = callback, observers = {} }
		port.handles[#port.handles + 1] = handle
		if port.on_after then port.on_after(handle) end
		return handle, port.commits ~= false
	end
	function port.onSettled(handle, observer)
		if port.observer_mode == "throw" then error("SETTLEMENT_OBSERVER_THROW") end
		if port.observer_mode == "false" then return false end
		if handle.timer == nil then observer(); return true end
		handle.observers[#handle.observers + 1] = observer
		return true
	end
	--- Settles a handle: the native timer is gone, its observers are told.
	--- @param handle table
	function port.settle(handle)
		handle.timer = nil
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	function port.cancel(handle)
		port.cancels = port.cancels + 1
		if port.on_cancel then port.on_cancel(handle) end
		if port.cancel_mode == "throw" then error("SCHEDULER_CANCEL_THROW") end
		if port.cancel_mode == "false" then return false end
		-- A scheduler may stop the timer now and tell its observers later.
		if port.tells_later then handle.timer = nil; return true end
		if handle.timer ~= nil then port.settle(handle) end
		return true
	end
	return port
end

--- Creates the observations of one world.
--- @param options table
--- @return table world
local function new_world(options)
	return {
		backend = options.backend or "ollama",
		blocked_calls = {},
		cancels = 0,
		dismiss_delays = {},
		dismiss_resets = 0,
		fetches = {},
		hides = 0,
		hotstring_rows = false,
		logs = {},
		now = 1000,
		rescan_suppressions = {},
		shared_stacks = {},
		shown = {},
		timers = {},
	}
end

--- Installs the warmup, application filter and typing statistics doubles.
--- @param world table
local function install_neighbours(world)
	package.loaded["ai.engine.local_servers.warmup_controller"] = {
		init = function() return true end,
		schedule_warmup_with_retry = function() return true end,
		stop = function() return true end,
	}
	for _, name in ipairs({ "mlx", "ollama", "remote" }) do
		package.loaded["ai.engine.api." .. name] = {
			resume_warmup = function() return true end,
			stop_warmup = function() return true end,
		}
	end
	package.loaded["ai.engine.prediction.app_filter"] = {
		focused_app_id = function() return world.focused_app end,
		is_blocked = function(state, apps, url_bars, secure_fields)
			world.blocked_calls[#world.blocked_calls + 1] = {
				state = state, apps = apps, url_bars = url_bars, secure_fields = secure_fields,
			}
			return false
		end,
	}
	package.loaded["metrics.engine"] = {
		log_llm = function() end,
		log_llm_dismissed = function() end,
		log_llm_failed = function() end,
		log_llm_suggested = function() end,
	}
end

--- Loads the real engine and gives it its shared state.
--- @param world table
--- @param options table
local function start_engine(world, options)
	world.engine = require("ai.engine.prediction.engine")
	world.state = {
		buffer = options.buffer or "hello world ",
		mappings = {},
		DELAYS = { llm_prediction = 7 },
		suppress_rescan_keep_buffer = function(seconds)
			world.rescan_suppressions[#world.rescan_suppressions + 1] = seconds
			return true
		end,
	}
	if options.uninitialized ~= true then
		helpers.assert_eq(world.engine.init(world.state,
			options.scheduler and { TimerScheduler = options.scheduler } or nil), true)
	end
	world.logs = {}
end

--- Adds the assertions on what the engine logged and publishes.
--- @param world table
local function install_assertions(world)
	--- Asserts that a line at one level matches a predicate, listing what was logged instead.
	local function assert_line(level, expected, matches)
		for _, line in ipairs(world.logs) do
			if line.level == level and matches(line.text) then return end
		end
		error(level .. " line expected: " .. expected .. "\nlogged: " .. helpers.inspect(world.logs), 3)
	end

	-- One exact line at one level.
	world.assert_logged = function(level, text)
		assert_line(level, text, function(logged) return logged == text end)
	end

	-- A line that starts with a text and carries a detail: the rest is a traceback.
	world.assert_logged_prefix = function(level, prefix, detail)
		assert_line(level, prefix .. "…" .. (detail or ""), function(logged)
			return logged:sub(1, #prefix) == prefix and (detail == nil or logged:find(detail, 1, true) ~= nil)
		end)
	end

	-- The value of one engine-owned setting.
	world.setting = function(key)
		local found, value = world.engine.get_llm_runtime_setting(key)
		helpers.assert_eq(found, true, "the engine must own " .. key)
		return value
	end
end

--- Runs a test body against one fresh engine.
--- @param options table|nil { defaults, profiles, backend, buffer, scheduler, manifest_reader,
---        uninitialized }.
--- @param body function Receives the world.
function M.run(options, body)
	options = options or {}
	helpers.with_stub_scope(OWNED_MODULES, function()
		helpers.load_with_stubs("core.logger.engine.logger", {
			application = {
				frontmostApplication = function()
					return { title = function() return "FixtureApp" end }
				end,
			},
		})
		local world = new_world(options)
		install_logger(world)
		install_timers(world)
		install_core(world, options)
		install_tooltip(world)
		install_neighbours(world)
		if options.manifest_reader then
			package.loaded["menu.engine.manifest_reader"] = options.manifest_reader
		end
		start_engine(world, options)
		install_assertions(world)
		body(world)
	end)
end

return M
