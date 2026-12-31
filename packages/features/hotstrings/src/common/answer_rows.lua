--- common/hotstrings/engine/answer_rows.lua

--- ==============================================================================
--- MODULE: Quick Answer Rows (shared)
--- DESCRIPTION:
--- The menu rows of what « = » does after a sum or a question (matcher/answers.lua):
--- the choice each one shows, and what a choice does.
---
--- FEATURES & RATIONALE:
--- 1. One row per answerer, from the list the engine asks: an answerer added there
---    has its row on macOS and Linux with nothing written in either menu.
--- ==============================================================================

local M = {}

local Answers = require("hotstrings.engine.matcher.answers")

local SECTION = "hotstrings."

--- Gives a menu its commands and its state getters.
--- @param rows table { commands, state_getters } of the menu being built.
--- @param mode_of function(leaf) -> string The choice in use.
--- @param choose function(leaf, mode) -> any Saves a choice.
function M.install(rows, mode_of, choose)
	for _, leaf in ipairs(Answers.LEAVES) do
		rows.commands[leaf] = function(mode) return choose(leaf, mode) end
		rows.state_getters[SECTION .. leaf] = function() return mode_of(leaf) end
	end
end

return M
