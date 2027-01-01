--- common/hotstrings/engine/matcher/answers/rows.lua

--- ==============================================================================
--- MODULE: Quick Answer Rows (shared)
--- DESCRIPTION:
--- The menu rows of what « = » does after a sum or a question (door.lua): the choice
--- each one shows, and what a choice does, on macOS and Linux.
---
--- FEATURES & RATIONALE:
--- 1. One line of WIRING per answerer, and neither menu changes: a test holds the
---    table to the answerers of the door.
--- ==============================================================================

local M = {}

local COMMAND = require("settings.engine.keys").COMMAND
local KEY = require("settings.engine.keys").KEY

--- Each command that chooses what an answerer does, with its setting.
M.WIRING = {
	{ id = COMMAND.TYPED_SUMS, setting = KEY.HOTSTRINGS_TYPED_SUMS },
	{ id = COMMAND.QUICK_UNITS, setting = KEY.HOTSTRINGS_QUICK_UNITS },
	{ id = COMMAND.QUICK_CURRENCIES, setting = KEY.HOTSTRINGS_QUICK_CURRENCIES },
	{ id = COMMAND.QUICK_TIMES, setting = KEY.HOTSTRINGS_QUICK_TIMES },
	{ id = COMMAND.QUICK_DATES, setting = KEY.HOTSTRINGS_QUICK_DATES },
	{ id = COMMAND.QUICK_NUMBERS, setting = KEY.HOTSTRINGS_QUICK_NUMBERS },
}

--- Gives a menu its commands and its state getters.
--- @param rows table { commands, state_getters } of the menu being built.
--- @param mode_of function(leaf) -> string The choice in use.
--- @param choose function(leaf, mode) -> any Saves a choice.
function M.build(rows, mode_of, choose)
	for _, wire in ipairs(M.WIRING) do
		rows.commands[wire.id] = function(mode) return choose(wire.id, mode) end
		rows.state_getters[wire.setting] = function() return mode_of(wire.id) end
	end
end

return M
