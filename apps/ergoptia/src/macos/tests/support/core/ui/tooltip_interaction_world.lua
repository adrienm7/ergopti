--- tests/support/core/ui/tooltip_interaction_world.lua

--- ==============================================================================
--- MODULE: Tooltip Interaction Recording World
--- DESCRIPTION:
--- Loads one of the two interactive tooltip owners (hotstring or llm) over
--- event taps, timers, a deferred-action queue and a renderer that all record
--- their calls and can be made to fail one by one.
---
--- FEATURES & RATIONALE:
--- 1. Nothing runs by itself: a test fires a tap, a timer or the queue, so every
---    order of callbacks the run loop could produce is written out.
--- 2. The native doubles keep the real contracts: a tap answers isEnabled(), a
---    timer running() and stop(), a context watcher returns itself from start()
---    and stop(), and hs.timer.doAfter answers the timer it armed.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.HOTSTRING = "core.ui.ui.tooltip.hotstring"
M.LLM = "core.ui.ui.tooltip.llm"
M.KEY_SETTLE_SEC = 0.03
M.TYPES = { leftMouseDown = 101, rightMouseDown = 102, scrollWheel = 103, keyDown = 104, flagsChanged = 105 }
-- Every key the owners name, each with its own code.
M.KEYS = {
	RETURN = 36, ENTER = 76, TAB = 48, ESCAPE = 53, LEFT_ARROW = 123, RIGHT_ARROW = 124, DOWN_ARROW = 125, UP_ARROW = 126,
	F13_KARABINER_RETURN = 201, F14_KARABINER_BACKSPACE = 202, F15_KARABINER_ESCAPE = 203, F18_KARABINER_DELETE = 204,
	F16_LLM_CHAIN_SIGNAL = 205, F17_CYCLE_WINDOWS = 206, F20_LAYER_NAV_ENTERED = 207, F19_LAYER_NAV_EXITED = 208,
	LAYER_SYN_1 = 209, LAYER_SYN_2 = 210, LAYER_SYN_3 = 211, CONTEXT_MENU_TAP_HOLD_MODIFIER = 212,
}
-- The keys that never dismiss a tooltip: the physical modifiers and the owned sentinels.
M.IGNORED = { 54, 55, 56, 58, 59, 60, 53, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212 }

local OWNERS = {
	M.HOTSTRING, M.LLM, "core.logger.engine.logger", "core.events.timer_scheduler", "diagnostics.adapters.event_provenance",
	"platform.input.synthetic_input", "platform.input.keycodes", "core.timing.engine.timings", "core.ui.ui.tooltip.preview_requests",
	"core.ui.ui.tooltip.config", "core.ui.ui.tooltip.renderer", "core.ui.ui.tooltip.dequeue", "platform.input.key_state",
	"hotstrings.engine.expander.control_sentinels", "core.i18n.engine.i18n", "metrics.engine.perf.hotpath_profiler",
	"core.logger.engine.perf_budget",
}

--- A configuration with distinct values.
local function config()
	return {
		fonts = { main = "Main", bold = "Bold" }, sizes = { main = 14, hint = 11, info = 9, gap = 4 },
		layout = { label_gap = 16, llm_max_content_width = 800 },
		colors = {
			loading_text = { white = 0.81 }, sep = { white = 0.82 }, invis = { white = 0.83 }, cursor = { white = 0.84 },
			cmd_dim = { white = 0.85 }, hint = { white = 0.86 }, info_bar = { white = 0.87 }, loading = { white = 0.88 },
			corr_sel = { white = 0.89 }, nw_sel = { white = 0.91 }, unsel_gray = { white = 0.92 },
		},
		settings = { timeout_sec = 6, llm_timeout_sec = 8, colorization_enabled = true },
		timing = { timeout_decrement_sec = 0.25, timeout_floor_sec = 0.5, safety_timeout_sec = 9 },
		llm_ui = {
			active_prefix = "> ", inactive_align_char = "~", slot_placeholder = "slot", footer_space_divider = " ",
			footer_combined_sep = "|", hint_accept_key = "tab", hint_nav_left_keys = "shift+tab", hint_nav_right_keys = "tab",
			hint_arrow_left = "UP", hint_arrow_right = "DOWN", hint_arrow_sep_left = "<", hint_arrow_sep_right = ">",
			shortcut_spec = { order = { "ctrl", "alt" }, joiner = "+", label = function(name) return name:upper() end },
		},
	}
end

--- Installs a logger that keeps every record.
local function install_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, message = message, n = select("#", ...), ... }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	--- The records of one level since the last look at it.
	function world.logged(level)
		local kept, records = {}, {}
		for _, record in ipairs(world.logs) do
			if record.level == level then records[#records + 1] = record else kept[#kept + 1] = record end
		end
		world.logs = kept
		return records
	end
end

--- Installs the registries and the latency recorders.
local function install_data(world)
	package.loaded["core.timing.engine.timings"] = {
		sec = function(section, key)
			assert(section == "tooltip" and key == "preview_render_throttle_ms", "an unknown delay")
			return M.KEY_SETTLE_SEC
		end,
		ms = function(section, key)
			assert(section == "budgets" and key == "prediction_display_ms", "an unknown budget")
			return 900
		end,
	}
	package.loaded["core.logger.engine.perf_budget"] = { judge = function(_, tag, name, value, budget)
		world.latencies[#world.latencies + 1] = { tag, name, value, budget() }
	end }
	package.loaded["metrics.engine.perf.hotpath_profiler"] = {
		now = function() return 77 end,
		log_if_slow = function(label, start) world.latencies[#world.latencies + 1] = { label, start } end,
	}
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key)
			if key:find("hint_accept", 1, true) then return "<" .. key .. " {1}>" end
			return "<" .. key .. ">"
		end,
		format = function(key, ...) return "<" .. key .. ":" .. table.concat({ ... }, ",") .. ">" end,
	}
	package.loaded["core.ui.ui.tooltip.config"] = world.config
end

--- Installs the input ports: provenance, key state, sentinels and the deferred queue.
local function install_input(world)
	package.loaded["platform.input.keycodes"] = M.KEYS
	package.loaded["platform.input.key_state"] = { get_shift_side = function() return world.shift_side end }
	package.loaded["hotstrings.engine.expander.control_sentinels"] = {
		NAV_LAYER_ENTERED = "entered", NAV_LAYER_EXITED = "exited",
		set_listener = function(name, listener) world.listener = { name = name, publish = listener } end,
	}
	package.loaded["diagnostics.adapters.event_provenance"] = {
		STATUS_UNREADABLE = "unreadable",
		classify_with_fence = function(event, consumer)
			world.classified[#world.classified + 1] = consumer
			if event.on_classify then event.on_classify() end
			return event.provenance, event.status or "foreign", event.fence
		end,
	}
	local function defer(consumed)
		return function(label, fn)
			if world.refuse_deferral then return false end
			world.deferred[#world.deferred + 1] = { label = label, fn = fn, consumed = consumed }
			return true
		end
	end
	package.loaded["platform.input.synthetic_input"] = {
		defer_after_callback = defer(nil), defer_consumed_input_action = defer(true),
	}
	--- Runs the deferred actions, in order, and answers their labels.
	function world.drain()
		local queue, labels = world.deferred, {}
		world.deferred = {}
		for index, action in ipairs(queue) do labels[index] = action.label; action.fn() end
		return labels
	end
end

--- Installs the scheduler the key dismissal waits through.
local function install_scheduler(world)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn)
			if world.refuse_schedule then return nil, false end
			local handle = { delay = delay, fn = fn, live = true, cancels = 0 }
			world.scheduled[#world.scheduled + 1] = handle
			return handle, true
		end,
		cancel = function(handle)
			handle.cancels = handle.cancels + 1
			if world.refuse_cancel then return false end
			handle.live = false
			return true
		end,
		hotstring_time = function() return world.clock end,
	}
end

--- What a renderer call answers: its hook's answer, the declared one, or true.
local function answer(world, name)
	local hook = world.hooks[name]
	if hook then
		local results = table.pack(hook())
		if results.n > 0 then return results[1] end
	end
	if world.answers[name] ~= nil then return world.answers[name] end
	return true
end

--- Measures a styled text: ten points a byte, twelve in bold.
local function measure(world, _, index, text)
	world.measured = (world.measured or 0) + 1
	assert(index == 3, "the predictions are measured with their own text element")
	local width = 0
	for _, piece in ipairs(text.pieces) do
		local font = piece[2] and piece[2].font
		width = width + #piece[1] * (font and font.name == "Bold" and 12 or 10)
	end
	return { w = width, h = 20 }
end

--- Installs a renderer that records its calls and which surfaces are shown.
local function install_renderer(world)
	local renderer = { ELEM_INFO = 6, shown = {},
		canvas = { minimumTextSize = function(...) return measure(world, ...) end } }
	for name, surface in pairs({ render = "standard", render_stacked = "stacked" }) do
		renderer[name] = function(content, state, on_shown)
			world.note(name)
			world.drawn, world.drawn_state, world.state_at_draw = content, state, {}
			for key, value in pairs(state) do world.state_at_draw[key] = value end
			renderer.shown[surface] = true
			if not world.skip_callback then on_shown() end
			return answer(world, name)
		end
	end
	for name, surface in pairs({ hide = "standard", hide_stacked = "stacked" }) do
		renderer[name] = function()
			world.note(name)
			local result = answer(world, name)
			if result == true then renderer.shown[surface] = nil end
			return result
		end
	end
	renderer.set_element_text = function(...) world.partial = table.pack(...); return answer(world, "set_element_text") end
	world.renderer = renderer
	package.loaded["core.ui.ui.tooltip.renderer"] = renderer
end

--- Builds a styled text that keeps its pieces.
local function styled(pieces)
	return setmetatable({ pieces = pieces }, { __concat = function(left, right)
		local joined = table.move(left.pieces, 1, #left.pieces, 1, {})
		return styled(table.move(right.pieces, 1, #right.pieces, #joined + 1, joined))
	end })
end

--- hs.timer.doAfter over timers the test delivers.
local function arm_timer(world, delay, fn)
	local timer = { delay = delay, fn = fn, live = true, stops = 0 }
	function timer:running() return self.live end
	function timer:stop() self.stops = self.stops + 1; self.live = false; return self end
	--- Delivers the timer as the run loop does: it is over, then its callback runs.
	function timer:fire() self.live = false; self.fn() end
	world.timers[#world.timers + 1] = timer
	if not world.on_timer then return timer end
	local result = world.on_timer(timer, #world.timers)
	-- A timer the service never answered was never armed.
	if result == nil then timer.live = false end
	return result
end

--- hs.eventtap.new over taps the test feeds.
local function make_tap(world, types, fn)
	local tap = { types = types, fn = fn, enabled = false, starts = 0, stops = 0 }
	function tap:start() self.starts = self.starts + 1; self.enabled = true; return self end
	function tap:stop() self.stops = self.stops + 1; self.enabled = false; return self end
	function tap:isEnabled() return self.enabled end
	world.taps[#world.taps + 1] = tap
	if world.on_tap then return world.on_tap(tap, #world.taps) end
	return tap
end

--- A native Space or window watcher.
local function make_context(world, kind, fn)
	local watcher = { kind = kind, fn = fn, started = 0, stopped = 0 }
	function watcher:start(...)
		self.started, self.running, self.events = self.started + 1, true, (...)
		self.argument_count = select("#", ...)
		return self
	end
	function watcher:stop() self.stopped = self.stopped + 1; self.running = false; return self end
	world.contexts[#world.contexts + 1] = watcher
	if world.on_context then return world.on_context(watcher, #world.contexts) end
	return watcher
end

--- Installs the hs surface the owners call.
local function install_native(world)
	world.window = { newWatcher = function(_, fn) return make_context(world, "window", fn) end }
	_G.hs = {
		styledtext = { new = function(text, attributes)
			assert(type(text) == "string", "a styled text is made from a string")
			return styled({ { text, attributes } })
		end },
		timer = {
			doAfter = function(delay, fn) return arm_timer(world, delay, fn) end,
			secondsSinceEpoch = function() return world.epoch end,
		},
		eventtap = { event = { types = M.TYPES }, new = function(types, fn) return make_tap(world, types, fn) end },
		spaces = { watcher = { new = function(fn) return make_context(world, "space", fn) end } },
		uielement = { watcher = { elementDestroyed = "destroyed" } },
		window = { focusedWindow = function() return world.window end },
	}
	--- The timers still armed.
	function world.armed()
		local armed = {}
		for _, timer in ipairs(world.timers) do if timer.live then armed[#armed + 1] = timer end end
		return armed
	end
	--- The taps still enabled.
	function world.listening()
		local enabled = {}
		for _, tap in ipairs(world.taps) do if tap.enabled then enabled[#enabled + 1] = tap end end
		return enabled
	end
end

--- Runs a scenario on a freshly loaded owner.
--- @param module_name string M.HOTSTRING or M.LLM.
--- @param callback function Receives the owner and the world.
function M.run(module_name, callback)
	helpers.with_stub_scope(OWNERS, function()
		local world = { taps = {}, timers = {}, deferred = {}, scheduled = {}, logs = {}, events = {}, contexts = {},
			clock = 100, epoch = 1000, answers = {}, hooks = {}, config = config(), classified = {}, latencies = {} }
		function world.note(...) world.events[#world.events + 1] = select("#", ...) > 1 and { ... } or ... end
		--- The events recorded since the last look.
		function world.take() local events = world.events; world.events = {}; return events end
		for _, install in ipairs({ install_logger, install_data, install_input, install_scheduler, install_renderer, install_native }) do
			install(world)
		end
		callback(require(module_name), world)
	end)
end

--- A physical key event.
--- @param keycode any
--- @param flags table|nil
--- @param characters string|nil
--- @return table
function M.key(keycode, flags, characters)
	return {
		getKeyCode = function() return keycode end,
		getFlags = function() return flags or {} end,
		getCharacters = function(_, clean) assert(type(clean) == "boolean", "clean is asked explicitly"); return characters end,
	}
end

--- Runs an action whenever a named port is called; the answer it gives, if any, wins.
function M.once(world, name, action)
	world.hooks[name] = function() world.hooks[name] = nil; return action() end
end

return M
