--- tests/support/core/ui/preview_fixture.lua

--- ==============================================================================
--- MODULE: Hotstring Preview Fixture (Linux)
--- DESCRIPTION:
--- The real preview over recording doubles of its native seams: the renderer,
--- the timers, the clock, the two placement frames and the AT-SPI caret. Each
--- double keeps what it received and runs an optional hook inside the call, for
--- the cases where a lifecycle call arrives in the middle of another one.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local RENDERER = "core.ui.adapters.graphics_renderer"
local PREVIEW = "core.ui.ui.tooltip.preview"

--- The modules a case replaces, all put back at its end.
local REPLACED = { RENDERER, PREVIEW, "core.events.timer_scheduler", "core.ui.ui.tooltip.surface_guard",
	"core.ui.ui.tooltip.placement_frames", "core.ui.ui.tooltip.prewarm", "core.ui.engine.display_server",
	"core.logger.engine.shim", "core.logger.engine.monotonic", "platform.focus.atspi_focus",
	"platform.focus.atspi_caret", "hotstrings.engine.magic_key",
	"hotstrings.engine.catalogue.personal_info_fields" }

M.STYLE = { positioning = { window_bottom_inset = 12, max_caret_height = 80 } }

--- One candidate that fires.
--- @param text string Its trigger and replacement.
--- @param fields table|nil Fields that replace the defaults.
--- @return table
function M.candidate(text, fields)
	local candidate = { trigger = text, replacement = text, group = "autocorrection", section = "words", fires = true }
	for key, value in pairs(fields or {}) do candidate[key] = value end
	return candidate
end

--- Runs the hook of a double once, so a hook that calls back does not recurse.
--- @param state table
--- @param name string
local function run_hook(state, name)
	local hook = state.hooks[name]
	state.hooks[name] = nil
	if hook then hook() end
end

--- The renderer double. `state.show` and `state.hide` answer the native calls.
--- @param state table
--- @return table
local function renderer_double(state)
	return {
		is_available = function() return state.available end,
		is_visible = function() return state.visible end,
		show = function(rows, opts)
			state.shows[#state.shows + 1] = { rows = rows, opts = opts }
			run_hook(state, "show")
			return state.show()
		end,
		hide = function()
			state.hides = state.hides + 1
			run_hook(state, "hide")
			return state.hide()
		end,
		move = function(anchor)
			state.moves[#state.moves + 1] = anchor
			return state.move()
		end,
		destroy = function()
			state.destroys = state.destroys + 1
			run_hook(state, "destroy")
			return state.destroy()
		end,
		set_announcements_enabled = function(value) state.announced[#state.announced + 1] = value end,
		paint_offscreen = function(rows, opts) state.painted[#state.painted + 1] = { rows = rows, opts = opts } end,
		realize_window = function() state.realized = state.realized + 1 end,
	}
end

--- The timer double: a timer fires only when the case calls its `fn`.
--- @param state table
--- @return table
local function scheduler_double(state)
	return {
		after = function(delay, fn)
			local handle = { armed = true, delay = delay, fn = fn }
			state.timers[#state.timers + 1] = handle
			run_hook(state, "after")
			return state.after(handle)
		end,
		cancel = function(handle)
			state.cancels[#state.cancels + 1] = handle or "nothing"
			run_hook(state, "cancel")
			if handle then handle.armed = false end
			if state.cancel_error then error(state.cancel_error, 0) end
			return true
		end,
	}
end

--- A logger that keeps the level and the formatted text of each message.
--- @param state table
--- @return table
local function logger_double(state)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(source, format, ...)
			state.logs[#state.logs + 1] = { level = level, source = source, text = format:format(...) }
		end
	end
	return logger
end

--- How many messages of a level were logged.
--- @param state table
--- @param level string
--- @return integer
function M.logged(state, level)
	local count = 0
	for _, entry in ipairs(state.logs) do
		if entry.level == level then count = count + 1 end
	end
	return count
end

--- The recording state of one case, with the answers of a session where all works.
--- @return table
local function new_state()
	local state = {
		available = true, visible = false, now = 5, x11 = true, delay = nil,
		shows = {}, hides = 0, moves = {}, destroys = 0, announced = {}, painted = {}, realized = 0,
		timers = {}, cancels = {}, logs = {}, resolved = {}, hooks = {}, prewarm = nil,
		screen = nil, window = nil, caret = nil,
		show = function() return true end,
		hide = function() return true end,
		move = function() return true end,
		destroy = function() return true end,
		after = function(handle) return handle end,
	}
	--- The delay cascade: records what is asked, then answers.
	state.answer = function() return { show_tooltip = true, delay = state.delay } end
	state.config = { resolve = function(group, section)
		state.resolved[#state.resolved + 1] = { group = group, section = section }
		run_hook(state, "resolve")
		return state.answer(group, section)
	end }
	return state
end

--- Runs one case over a fresh preview and puts every replaced module back.
--- @param options table|nil { init = table|false } What init receives, false for no init.
--- @param body function Receives the preview and the state.
function M.run(options, body)
	local restore = helpers.keep_loaded(REPLACED)
	local state = new_state()
	local ok, failure = pcall(function()
		for _, name in ipairs(REPLACED) do package.loaded[name] = nil end
		state.renderer = renderer_double(state)
		package.loaded["core.logger.engine.shim"] = logger_double(state)
		package.loaded[RENDERER] = state.renderer
		package.loaded["core.events.timer_scheduler"] = scheduler_double(state)
		package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return state.now end }
		package.loaded["core.ui.ui.tooltip.placement_frames"] = {
			screen = function() return state.screen end,
			focused_window = function() return state.window end,
		}
		package.loaded["core.ui.ui.tooltip.prewarm"] = { ROWS = { { text = "Aa" } },
			start = function(steps) state.prewarm = steps end }
		package.loaded["core.ui.engine.display_server"] = { is_x11 = function() return state.x11 end }
		-- The caret belongs to the snapshot of the focused field: any other
		-- argument answers nothing, as the real cache does.
		local snapshot = {}
		package.loaded["platform.focus.atspi_focus"] = { cached_snapshot = function() return snapshot end }
		package.loaded["platform.focus.atspi_caret"] = { cached = function(asked)
			return rawequal(asked, snapshot) and state.caret or nil
		end }
		package.loaded["hotstrings.engine.magic_key"] = { display = function() return "★ (ù)" end }
		state.guard = require("core.ui.ui.tooltip.surface_guard")
		local preview = require(PREVIEW)
		local init = options and options.init
		if init ~= false then
			init = init or {}
			init.style = init.style or M.STYLE
			init.config = init.config or state.config
			preview.init(init)
		end
		body(preview, state)
	end)
	restore()
	if not ok then error(failure, 0) end
end

--- Shows one row that lives for one second.
--- @param preview table
--- @param state table
--- @param text string
--- @return boolean drawn
function M.show(preview, state, text)
	state.delay = 1
	return preview.show({ M.candidate(text) }, "star")
end

--- Shows one row, then fails to hide it: the preview now owes the surface.
--- @param preview table
--- @param state table
function M.owe(preview, state)
	M.show(preview, state, "owed")
	state.hide = function() return false end
	helpers.assert_eq(preview.hide(), false)
	helpers.assert_eq(state.hides, 1)
end

return M
