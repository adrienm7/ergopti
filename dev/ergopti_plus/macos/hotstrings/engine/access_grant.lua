--- hotstrings/engine/access_grant.lua

--- ==============================================================================
--- MODULE: Typing Context After The Accessibility Grant
--- DESCRIPTION:
--- Puts the typing engine back to an unknown context once macOS lets its event
--- taps run: keys typed while they waited were never seen, and the focused
--- window could not be read.
---
--- FEATURES & RATIONALE:
--- 1. The same reset as after a tap outage (the watchdog of expander/init.lua): a buffer
---    that no longer reads what is on screen must expand nothing.
--- 2. A pause stays a pause: the text context is left to its resume.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local LayoutEmulation = require("layouts.engine.registry.emulation")
local km_utils = require("hotstrings.engine.expander.utils")

local LOG = "keymap.access_grant"

--- Resets what the engine believed before its taps ran.
--- @param core_state table The engine's shared state.
--- @param one_shot_shift table|nil The one-shot Shift owner.
--- @param reset_shift_side function Forgets which Shift is held.
--- @param invalidate_context function Marks the text context unknown.
function M.resume(core_state, one_shot_shift, reset_shift_side, invalidate_context)
	reset_shift_side()
	if one_shot_shift then one_shot_shift.reset() end
	LayoutEmulation.reset()
	if km_utils.prewarm_ignored_win_watchers(
		core_state.ignored_window_titles, core_state.ignored_window_patterns) ~= true then
		Logger.warn(LOG, "Ignored-window tracking stays fail-closed after the Accessibility grant.")
	end
	if core_state.processing_paused ~= true then invalidate_context() end
end

--- Runs M.resume each time the event tap gate opens on a started engine.
--- @param started function fn() -> boolean
--- @param ... any The arguments of M.resume.
function M.follow(started, ...)
	local arguments = table.pack(...)
	require("keyboard.adapters.event_tap_gate").on_change("keymap", function(open)
		if open and started() then M.resume(table.unpack(arguments, 1, arguments.n)) end
	end)
end

return M
