--- tests/support/ai/engine_requests_fixture.lua

--- ==============================================================================
--- MODULE: Prediction Engine Request World
--- DESCRIPTION:
--- Runs one test against a fresh real prediction engine whose neighbours are
--- observable: the AI core, the tooltip, the metrics and the logger are recorded
--- doubles with the real modules' surface; the timer scheduler, the prompt
--- builder, the streaming handler, the application filter and the request plan
--- are the real ones.
---
--- FEATURES & RATIONALE:
--- 1. No leak: the whole package cache and the `hs` global are restored when the
---    test ends, whether it passed or not.
--- 2. Faults at the ports: every double is a plain table looked up at call time,
---    so a test replaces one entry to refuse, raise or re-enter.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- The engine defaults of a world, chosen away from the shared defaults so a
--- setting that is ignored shows.
--- @return table defaults
local function make_defaults()
	return {
		llm_enabled = true,
		llm_temperature = 0.35,
		llm_context_length = 4000,
		llm_min_words = 1,
		llm_max_words = 0,
		llm_num_predictions = 3,
		llm_pred_indent = 2,
		llm_val_modifiers = { "alt" },
		llm_nav_modifiers = { "ctrl" },
		llm_show_info_bar = false,
		llm_sequential_mode = false,
		llm_debounce = 0.2,
		llm_min_request_interval = 0,
		llm_auto_raise_temp = false,
		llm_streaming = true,
		llm_streaming_multi = false,
		llm_instant_on_word_end = false,
		llm_inline_autotype = false,
		llm_disable_url_bars = false,
		llm_disable_password_fields = false,
	}
end

--- Records every call of a double under its name, then answers.
--- @param world table
--- @param prefix string "core" or "tooltip".
--- @param name string Function name.
--- @param answer function|nil Computes the result.
--- @return function recorded
local function recorded(world, prefix, name, answer)
	return function(...)
		world.calls[#world.calls + 1] = { name = prefix .. "." .. name, args = table.pack(...) }
		if answer then return answer(...) end
		return true
	end
end

--- Builds the AI core double.
--- @param world table
--- @param options table
--- @return table core
local function make_core(world, options)
	local function call(name, answer) return recorded(world, "core", name, answer) end
	local core = {
		DEFAULT_STATE = make_defaults(),
		get_current_model = function() return "test-model" end,
		get_backend = function() return "ollama" end,
		request_settings = function() return { backend = "ollama", model = "test-model" } end,
		get_active_profile = function() return world.active_profile end,
		find_profile = function(id) return world.profiles[id] end,
		is_backend_ready = function() return true end,
		get_runtime_llm_enabled = function() return true end,
		set_runtime_llm_enabled = function() return true end,
		set_llm_streaming = function() end,
		pause_deferred_profile_warmup = call("pause_deferred_profile_warmup"),
		cancel_streaming = call("cancel_streaming"),
		set_inference_client = call("set_inference_client"),
		fetch_llm_prediction = call("fetch_llm_prediction"),
		fetch_raw_completion = call("fetch_raw_completion"),
		fetch_raw_text = call("fetch_raw_text"),
	}
	for key, value in pairs(options.defaults or {}) do core.DEFAULT_STATE[key] = value end
	return core
end

--- Builds the tooltip double.
--- @param world table
--- @return table tooltip
local function make_tooltip(world)
	local function call(name, answer) return recorded(world, "tooltip", name, answer) end
	return {
		set_navigate_callback = function(callback) world.navigate_callback = callback end,
		set_enter_validates = call("set_enter_validates"),
		set_llm_timeout = call("set_llm_timeout"),
		set_chain_start = call("set_chain_start"),
		mark_chain_complete = call("mark_chain_complete"),
		reset_llm_timer = call("reset_llm_timer"),
		show = call("show"),
		show_loading = call("show_loading"),
		show_predictions = call("show_predictions"),
		get_current_index = function() return 2 end,
		navigate = call("navigate", function(delta) return delta end),
		make_diff_styled = function() return true end,
		tint = function(key) return { tint = key } end,
		glyph = function() return nil, nil end,
		is_hotstring_visible = function() return false end,
		has_visible_hotstring_rows = function() return false end,
		hide = call("hide"),
		hide_forced = call("hide_forced"),
		hide_forced_silent = call("hide_forced_silent"),
	}
end

--- Adds the reading helpers a test asserts through.
--- @param world table
local function add_readers(world)
	--- Every recorded call of one function, in order.
	function world.calls_of(name)
		local found = {}
		for _, call in ipairs(world.calls) do
			if call.name == name then found[#found + 1] = call.args end
		end
		return found
	end
	function world.count(name) return #world.calls_of(name) end
	--- How many records of one level hold a text.
	function world.logged(level, text)
		local count = 0
		for _, record in ipairs(world.logs) do
			if record.level == level and record.message:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
	function world.level_count(level) return world.logged(level, "") end
	--- The texts of the notices shown, in order.
	function world.notices()
		local texts = {}
		for _, args in ipairs(world.calls_of("tooltip.show")) do texts[#texts + 1] = args[1] end
		return texts
	end
	--- The native timers still armed, oldest first.
	function world.armed()
		local running = {}
		for _, timer in ipairs(_G.hs.timer.__timers) do
			if timer.running then running[#running + 1] = timer end
		end
		return running
	end
	--- Fires every armed timer once, not those armed meanwhile.
	function world.fire()
		for _, timer in ipairs(world.armed()) do if timer.running then timer:fire() end end
	end
end

--- Installs the recorded neighbours the engine requires.
--- @param world table
--- @param options table
local function install_doubles(world, options)
	local front_app = {
		title = function() return "FixtureApp" end,
		name = function() return "FixtureApp" end,
		bundleID = function() return "test.fixture" end,
		path = function() return "/Applications/Fixture.app" end,
		pid = function() return 42 end,
	}
	helpers.load_with_stubs("core.logger.engine.logger", {
		application = { frontmostApplication = function() return front_app end },
	})
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(module, message, ...)
			world.logs[#world.logs + 1] = {
				level = level, module = module, message = string.format(message, ...),
			}
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["hotstrings.engine.expander.utils"] = {
		is_ignored_window = function() return false end,
		window_mode_admits = function() return false end,
	}
	world.core = make_core(world, options)
	world.tooltip = make_tooltip(world)
	package.loaded["ai.engine"] = world.core
	package.loaded["core.ui.ui.tooltip"] = world.tooltip
	package.loaded["metrics.engine"] = {
		get_live_stats = function() return { wpm_physical = 0 } end,
		log_llm = function() end,
		log_llm_suggested = function() end,
		log_llm_dismissed = function(app, predictions)
			world.dismissed[#world.dismissed + 1] = { app = app, predictions = predictions }
		end,
	}
end

--- Loads the real owners the engine drives, observed or refused through one entry.
--- @param world table
local function observe_owners(world)
	world.handler = require("ai.engine.api.streaming_handler")
	local reset_failures = world.handler.reset_failure_count
	world.handler.reset_failure_count = function()
		world.failure_resets = world.failure_resets + 1
		return reset_failures()
	end
	world.warmup = require("ai.engine.local_servers.warmup_controller")
	world.warmup.schedule_warmup_with_retry = function(reason)
		world.warmups[#world.warmups + 1] = reason
		return true
	end
	world.filter = require("ai.engine.prediction.app_filter")
	world.filter.is_blocked = recorded(world, "filter", "is_blocked", world.filter.is_blocked)
	-- The injected timer port: the real scheduler behind replaceable entries
	world.scheduler = {}
	for name, fn in pairs(require("core.events.timer_scheduler")) do world.scheduler[name] = fn end
end

--- Serves live.json as another build would ship it, through the engine's file port.
--- @param debounce_ms number
local function serve_live_config(debounce_ms)
	local files = require("core.fs.adapters.file_system")
	local read = files.read
	files.read = function(path, ...)
		if path:find("ai/data/live.json", 1, true) then
			return string.format('{"debounce_ms": %d, "min_words": 0}', debounce_ms)
		end
		return read(path, ...)
	end
end

--- Builds one world. Runs inside the restored package cache of `M.run`.
--- @param options table
--- @return table world
local function build(options)
	local world = {
		calls = {}, logs = {}, dismissed = {}, warmups = {}, applied = {}, failure_resets = 0,
		profiles = options.profiles or {}, active_profile = options.active_profile,
	}
	install_doubles(world, options)
	observe_owners(world)
	if options.live_debounce_ms then serve_live_config(options.live_debounce_ms) end
	world.engine = require("ai.engine.prediction.engine")
	world.state = {
		buffer = options.buffer or "hello world",
		mappings = {},
		DELAYS = { llm_prediction = 7 },
		ignored_window_titles = {},
		ignored_window_patterns = {},
		suppress_rescan_keep_buffer = recorded(world, "state", "suppress_rescan_keep_buffer"),
	}
	add_readers(world)
	if options.skip_init ~= true then
		assert(world.engine.init(world.state, { TimerScheduler = world.scheduler }) == true,
			"the engine must accept its fixture")
		world.logs, world.calls = {}, {}
	end
	return world
end

--- Runs a test body against a fresh world and restores everything it touched.
--- @param options table|nil { buffer, defaults, profiles, active_profile, live_debounce_ms, skip_init }.
--- @param body function Receives the world.
function M.run(options, body)
	local saved, saved_hs = {}, rawget(_G, "hs")
	for name, module in pairs(package.loaded) do saved[name] = module end
	for name in pairs(saved) do
		if helpers.is_driver_module(name) then package.loaded[name] = nil end
	end
	local ok, err = xpcall(function() return body(build(options or {})) end, debug.traceback)
	for name in pairs(package.loaded) do
		if saved[name] == nil then package.loaded[name] = nil end
	end
	for name, module in pairs(saved) do package.loaded[name] = module end
	rawset(_G, "hs", saved_hs)
	if not ok then error(err, 0) end
end

--- Declares one case that runs in its own world.
--- @param name string Behaviour under test.
--- @param options table|nil World options.
--- @param body function Receives the world.
function M.it(name, options, body)
	helpers.it(name, function() M.run(options, body) end)
end

return M
