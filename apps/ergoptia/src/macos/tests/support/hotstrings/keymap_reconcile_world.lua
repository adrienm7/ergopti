--- tests/support/hotstrings/keymap_reconcile_world.lua

--- ==============================================================================
--- MODULE: Keymap Reconciliation World
--- DESCRIPTION:
--- The real keymap over a recording AI bridge and logger, with the two ways the
--- typed context is lost driven by hand: a change of window, and keys missed by
--- the tap (reported by the game chat owner).
--- ==============================================================================

local helpers = require("tests.helpers")
local Typing = require("tests.support.hotstrings.keymap_typing_world")

local M = {}

--- An AI bridge that records previews and lets the case close its runtime.
local function bridge(w)
	local function yes() return true end
	return setmetatable({
		init = yes, reset_quarantined_context = yes,
		reset_for_action_epoch = yes,
		invalidate_hotstring_preview = function() return w.refuse_revoke ~= true end,
		set_llm_nav_modifiers = function(value) w.forwarded = { "nav", value } end,
		set_llm_inline_autotype = function(value) w.forwarded = { "inline", value } end,
		reconcile_observation_gap = function() if w.on_reconcile then w.on_reconcile() end return true end,
		is_runtime_available = function() return w.available end,
		update_preview = function() w.previews = w.previews + 1 end,
		get_llm_enabled = function() return false end,
		handle_llm_keys = function() return false end,
	}, { __index = function() return function() return false end end })
end

--- The modules shared with the keymap before it loads.
local function doubles(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		logger[level] = function(_, message, ...)
			w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	local State = require("hotstrings.engine.expander.state")
	return {
		["core.logger.engine.logger"] = logger,
		["ai.engine.bridge"] = bridge(w),
		["hotstrings.engine.expander.state"] = setmetatable({ new = function(...)
			w.state = State.new(...)
			return w.state
		end }, { __index = State }),
		["hotstrings.engine.expander.game_chat_mode"] = setmetatable({
			key_down = function()
				local changed = w.lost
				w.lost = false
				-- In game mode the key is let through at once, nothing typed after the loss.
				local GameChat = require("layouts.engine.emulation.game_chat")
				return false, w.in_game and GameChat.GAME or GameChat.NONE, changed
			end,
			key_up = function() return "none" end,
		}, { __index = function() return function() return false end end }),
	}
end

--- Runs `body(world)` over a fresh keymap.
--- @param body function
function M.with(body)
	local w = { lines = {}, previews = 0, available = true, generation = 0, lost = false }
	Typing.with({ keep = doubles(w) }, function(typing)
		local Utils = package.loaded["hotstrings.engine.expander.utils"]
		Utils.is_ignored_window = function() return false, w.generation end
		Utils.focus_moved_since = function() return true end
		Utils.field_changed_since = function() return false end
		w.press, w.keymap, w.utils = typing.press, typing.keymap, Utils
		function w.change_window() w.generation = w.generation + 1 end
		function w.lose_keys() w.lost = true end
		--- Arms no more real timers; answers the reconciliation timers armed since.
		function w.hold_timers()
			local Scheduler = package.loaded["core.events.timer_scheduler"]
			local armed = {}
			Scheduler.after = function() return { timer = {} }, true end
			Scheduler.onSettled = function(handle, observer)
				armed[#armed + 1] = { handle = handle, observer = observer }
				return true
			end
			return armed
		end
		--- Starts the keymap and begins a driver action; answers a function that reports
		--- it finished, after whatever was typed meanwhile.
		function w.start_action()
			local Synthetic = package.loaded["platform.input.synthetic_input"]
			local listener
			local register = Synthetic.register_action_listener
			Synthetic.register_action_listener = function(id, fn, ...)
				listener = fn
				return register(id, fn, ...)
			end
			assert(typing.keymap.start() == true, "the keymap must start")
			local epoch = {}
			Synthetic.current_action_epoch = function() return epoch end
			return function() listener(epoch) end
		end
		--- How many lines of a level hold `text`.
		function w.logged(level, text)
			local count = 0
			for _, line in ipairs(w.lines) do
				if line:sub(1, #level) == level and line:find(text, 1, true) then count = count + 1 end
			end
			return count
		end
		body(w)
	end)
end

return M
