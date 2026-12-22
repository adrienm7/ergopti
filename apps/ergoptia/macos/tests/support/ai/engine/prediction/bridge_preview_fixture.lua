--- tests/support/ai/engine/prediction/bridge_preview_fixture.lua

--- ==============================================================================
--- MODULE: Bridge Preview Fixture
--- DESCRIPTION:
--- The real prediction bridge over a clock the test advances and a surface that
--- records what reaches it, for the tests of when a hotstring preview is drawn.
--- Its handle is the `open` of tests/lua/core_ui/tooltip_draw_throttle_contract.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"platform.input.synthetic_input", "core.events.timer_scheduler", "hotstrings.engine.expander.utils", "ai.engine",
	"ai.engine.prediction.engine", "metrics.engine", "core.ui.ui.tooltip", "core.ui.ui.tooltip.preview_requests",
	"ai.engine.bridge",
}
-- A deadline summed in seconds may land a rounding error after the millisecond
-- it names.
local DEADLINE_TOLERANCE_SEC = 1e-9

--- A scheduler in the native order: a handle settles, then its callback runs.
--- @param clock table { now = seconds }
--- @return table scheduler, table pending Array of armed handles.
local function new_scheduler(clock)
	local pending = {}
	local scheduler = { hotstring_time = function() return clock.now end }
	function scheduler.cancel(handle)
		if not handle.armed then return true end
		handle.armed = false
		for index, armed in ipairs(pending) do
			if armed == handle then table.remove(pending, index); break end
		end
		for _, observer in ipairs(handle.observers) do observer() end
		return true
	end
	function scheduler.onSettled(handle, observer)
		if not handle.armed then observer() else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	function scheduler.after(delay, callback)
		local handle = { armed = true, delay = delay, due = clock.now + delay, callback = callback, observers = {} }
		pending[#pending + 1] = handle
		return handle, true
	end
	return scheduler, pending
end

--- The doubles of everything around the bridge.
local function install_doubles(preview, scheduler)
	local epoch = {}
	package.loaded["platform.input.synthetic_input"] = { current_action_epoch = function() return epoch end }
	package.loaded["core.events.timer_scheduler"] = scheduler
	package.loaded["hotstrings.engine.expander.utils"] = {
		tokens_from_repl = function(value) return value end, plain_text = function(value) return value end }
	package.loaded["ai.engine"] = { DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true } }
	package.loaded["ai.engine.prediction.engine"] = {
		set_runtime_guard = function() end, init = function() return true end,
		get_llm_enabled = function() return false end, reset = function() return true end }
	package.loaded["metrics.engine"] = {}
	local function done() return true end
	package.loaded["core.ui.ui.tooltip"] = {
		set_runtime_guard = done, set_accept_callback = done, set_cancel_callback = done, set_on_show_callback = done,
		set_timeout = done, tint = function() return {} end, glyph = function() return nil, nil end,
		hide = done, hide_forced = done, hide_forced_silent = done,
		show_stacked = function(rows)
			if preview.refuse_draws then return false end
			preview.draws[#preview.draws + 1] = rows[1].text:match("repl:(%w+)")
			return true
		end,
	}
	package.loaded["core.ui.ui.tooltip.preview_requests"] = nil
end

--- Opens a bridge at 0 ms, nothing drawn yet.
--- @return table preview { draws, request(typed), hide(), advance(ms), waits(), requests, refuse_draws, close() }
function M.open()
	local previous, clock = {}, { now = 0 }
	for _, name in ipairs(MODULES) do previous[name] = package.loaded[name] end
	local preview = { draws = {}, refuse_draws = false }
	local scheduler, pending = new_scheduler(clock)
	install_doubles(preview, scheduler)
	local Bridge = helpers.load_with_stubs("ai.engine.bridge")
	preview.requests = require("core.ui.ui.tooltip.preview_requests")
	local state = {
		buffer = "", mappings = {}, groups = {}, magic_key = "★", no_rescan_until = 0,
		DELAYS = { dynamichotstrings = 1 }, preview_providers = { function(typed) return "repl:" .. typed end },
		is_repeat_feature_enabled = function() return false end,
	}
	require("ai.engine.api.context").seed(state, "", "")
	Bridge.init(state, { preview_star_enabled = true, preview_autocorrect_enabled = true })

	function preview.request(typed)
		state.buffer = typed
		Bridge.update_preview(typed)
	end
	function preview.hide() Bridge.reset_predictions(false) end
	--- Runs every timer due within the next milliseconds, in order.
	function preview.advance(ms)
		local stop = clock.now + ms / 1000
		while true do
			local next_due = nil
			for _, handle in ipairs(pending) do
				if handle.due <= stop + DEADLINE_TOLERANCE_SEC and (not next_due or handle.due < next_due.due) then
					next_due = handle
				end
			end
			if not next_due then break end
			clock.now = math.max(clock.now, math.min(next_due.due, stop))
			scheduler.cancel(next_due)
			next_due.callback()
		end
		clock.now = stop
	end
	--- The delays of the armed timers, shortest first.
	function preview.waits()
		local delays = {}
		for _, handle in ipairs(pending) do delays[#delays + 1] = handle.delay end
		table.sort(delays)
		return delays
	end
	function preview.close()
		for _, name in ipairs(MODULES) do package.loaded[name] = previous[name] end
	end
	return preview
end

return M
