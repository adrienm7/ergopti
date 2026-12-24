--- tests/support/ai/engine/prediction/engine_runtime_fixture.lua

--- ==============================================================================
--- MODULE: Prediction Engine Runtime Test Support
--- DESCRIPTION:
--- Loads a fresh real prediction engine whose settings, daemon-recovery and
--- telemetry owners can be driven one native event at a time. The scheduler, the
--- relaunch breaker, the request plan and the value checks are the real ones;
--- only the outer ports (backends, tooltip, keystats, native timers) are doubles,
--- and each records the exact arguments that reached it.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- Everything the engine captures at load time and this fixture replaces or needs fresh.
local OWNED_MODULES = {
	"ai.engine", "ai.engine.api.common", "ai.engine.api.mlx", "ai.engine.api.ollama",
	"ai.engine.api.remote", "ai.engine.api.streaming_handler", "ai.engine.agent.runner",
	"ai.engine.bridge", "ai.engine.local_servers.warmup_controller",
	"ai.engine.prediction.app_filter", "ai.engine.prediction.engine",
	"ai.engine.prediction.prompt_builder", "core.events.timer_scheduler",
	"core.fs.adapters.file_system", "core.fs.adapters.storage", "core.logger.engine.logger",
	"core.ui.engine.notifications", "core.ui.ui.tooltip", "metrics.engine",
	"shortcuts.engine.ai_actions", "shortcuts.engine.script_control",
}

--- The shared defaults, each value distinct from what a wrong or missing read gives.
--- @return table defaults
local function make_defaults()
	return {
		llm_enabled = true, llm_temperature = 0.35, llm_context_length = 3210,
		llm_min_words = 3, llm_max_words = 17, llm_num_predictions = 4, llm_pred_indent = 6,
		llm_val_modifiers = { "alt", "shift" }, llm_nav_modifiers = { "ctrl", "cmd" },
		llm_show_info_bar = true, llm_sequential_mode = true, llm_debounce = 0.45,
		llm_min_request_interval = 0.7, llm_auto_raise_temp = true, llm_streaming = true,
		llm_streaming_multi = true, llm_instant_on_word_end = true, llm_inline_autotype = true,
		llm_disable_url_bars = true, llm_disable_password_fields = true,
	}
end

--- Installs native timers the test fires itself, with the running() probe of a real one.
--- @param world table
local function install_native_timers(world)
	_G.hs.timer.absoluteTime = function() return world.now_ms * 1e6 end
	_G.hs.timer.secondsSinceEpoch = function() return world.now_ms / 1000 end
	_G.hs.timer.new = function(delay, callback)
		local timer = { delay = delay, callback = callback, live = false, stops = 0 }
		function timer:start()
			self.live = true
			if world.start_result ~= nil then return world.start_result end
			return self
		end
		function timer:stop()
			self.stops = self.stops + 1
			if world.refuse_stop then return false end
			self.live = false
			return self
		end
		function timer:running() return self.live end
		world.timers[#world.timers + 1] = timer
		return timer
	end
end

--- Builds a backend method that records its call and answers what the test planned.
--- @param world table
--- @param name string Name in world.calls, and the key of world.answers.
--- @return function
local function port(world, name)
	return function(...)
		world.calls[#world.calls + 1] = name
		world.args[name] = table.pack(...)
		local answer = world.answers[name]
		if type(answer) == "function" then return answer(...) end
		if answer ~= nil then return answer end
		return true
	end
end

--- Installs a logger whose lines the world keeps, formatted as the real one does.
--- @param world table
local function install_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(module, message, ...)
			local text = string.format(message, ...)
			world.logs[#world.logs + 1] = { level = level, module = module, text = text }
			if world.on_log then world.on_log(level, text) end
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- Installs the core the engine reads its defaults, model and backend from.
--- @param world table
--- @param overrides table|nil Defaults that differ from make_defaults().
local function install_core(world, overrides)
	world.defaults = make_defaults()
	for key, value in pairs(overrides or {}) do world.defaults[key] = value end
	world.core = {
		DEFAULT_STATE = world.defaults,
		get_current_model = function() return world.model end,
		get_backend = function() return world.backend end,
		get_active_profile = function() return { id = "seed", label = "Seed" } end,
		find_profile = function() return nil end,
		request_settings = function() return { backend = world.backend, model = world.model } end,
		is_backend_ready = function() return true end,
		get_runtime_llm_enabled = function() return true end,
		set_runtime_llm_enabled = port(world, "runtime gate"),
		set_llm_streaming = port(world, "core streaming"),
		set_llm_model_mlx = port(world, "mlx model"),
		set_llm_model_ollama = port(world, "ollama model"),
		cancel_streaming = port(world, "cancel streaming"),
		pause_deferred_profile_warmup = port(world, "profile warmup pause"),
	}
	package.loaded["ai.engine"] = world.core
end

--- Installs the warmup controller and the three backends.
--- @param world table
local function install_backends(world)
	package.loaded["ai.engine.local_servers.warmup_controller"] = {
		init = function(deps) world.warmup_deps = deps; return true end,
		schedule_warmup_with_retry = port(world, "schedule warmup"),
		stop = port(world, "controller stop"),
	}
	package.loaded["ai.engine.api.mlx"] = {
		stop_warmup = port(world, "mlx stop"), resume_warmup = port(world, "mlx resume"),
	}
	world.ollama = {
		stop_warmup = port(world, "ollama stop"),
		ensure_running = function(request)
			world.starts[#world.starts + 1] = request
			if world.on_start then return world.on_start(request) end
			return true
		end,
	}
	package.loaded["ai.engine.api.ollama"] = world.ollama
	package.loaded["ai.engine.api.remote"] = { stop_warmup = port(world, "remote stop") }
end

--- Installs what the user would see or have counted: tooltip, notices, keystats.
--- @param world table
local function install_surfaces(world)
	package.loaded["ai.engine.prediction.app_filter"] = {
		is_blocked = function() return false end, focused_app_id = function() return nil end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(...)
			world.notices[#world.notices + 1] = { ... }
			if world.on_notify then return world.on_notify() end
			return true
		end,
	}
	local function accept() return true end
	world.tooltip = {
		set_navigate_callback = accept, set_enter_validates = accept, set_llm_timeout = accept,
		reset_llm_timer = accept, set_chain_start = accept, mark_chain_complete = accept, show = accept,
		tint = function() return nil end,
		set_accent_color = port(world, "accent color"),
		show_loading = port(world, "show loading"), show_predictions = port(world, "show predictions"),
		hide = port(world, "hide"), hide_forced = port(world, "hide"), hide_forced_silent = port(world, "hide"),
	}
	package.loaded["core.ui.ui.tooltip"] = world.tooltip
	package.loaded["metrics.engine"] = {
		log_llm_dismissed = function(app, predictions)
			world.dismissed[#world.dismissed + 1] = { app = app, predictions = predictions }
			return true
		end,
	}
end

--- Gives the world the reads the assertions use.
--- @param world table
local function add_readers(world)
	--- Counts the calls one port received.
	function world.count(name)
		local total = 0
		for _, call in ipairs(world.calls) do if call == name then total = total + 1 end end
		return total
	end
	--- Counts the log lines of one level holding a plain text.
	function world.logged(level, text)
		local total = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(text, 1, true) then total = total + 1 end
		end
		return total
	end
	--- Reads one engine-owned setting through the public getter.
	function world.setting(key)
		local found, value = world.engine.get_llm_runtime_setting(key)
		helpers.assert_eq(found, true, "the engine owns " .. key)
		return value
	end
	--- Puts one answer on screen through the public answer surface.
	function world.show_answer(text)
		local session = world.engine.open_answer_surface("Fixture")
		helpers.assert_eq(world.engine.show_answers(session, { text }, 1), true, "the answer must paint")
	end
	--- Forgets what happened so far.
	function world.clear() world.calls, world.args, world.logs = {}, {}, {} end
end

--- Loads and initialises the real engine over the installed ports.
--- @param world table
--- @param options table See M.with_engine.
local function load_engine(world, options)
	-- The engine sees the real scheduler, each method of which a test may replace.
	world.real_scheduler = require("core.events.timer_scheduler")
	world.scheduler = setmetatable({}, { __index = world.real_scheduler })
	if options.before_load then options.before_load() end
	world.engine = require("ai.engine.prediction.engine")
	world.state = {
		buffer = "", llm_buffer = "", mappings = {}, DELAYS = { llm_prediction = 2 },
		suppress_rescan_keep_buffer = function() return true end,
	}
	helpers.assert_eq(world.engine.init(world.state, { TimerScheduler = world.scheduler }), true)
	if options.guard ~= false then world.engine.set_runtime_guard(function() return world.available end) end
	world.clear()
end

--- Runs `body(world)` against a fresh engine and restores every module it replaced.
--- @param options table { defaults, before_load, guard (false to install none) }
--- @param body function Receives the world.
function M.with_engine(options, body)
	helpers.with_stub_scope(OWNED_MODULES, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		local world = {
			answers = {}, args = {}, calls = {}, logs = {}, starts = {}, timers = {},
			dismissed = {}, notices = {}, now_ms = 1000, available = true,
			backend = "ollama", model = "seed-model",
		}
		install_native_timers(world)
		install_logger(world)
		install_core(world, options.defaults)
		install_backends(world)
		install_surfaces(world)
		add_readers(world)
		load_engine(world, options)
		body(world)
	end)
end

return M
