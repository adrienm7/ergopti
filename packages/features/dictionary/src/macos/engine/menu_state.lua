--- dictionary/engine/menu_state.lua

--- ==============================================================================
--- MODULE: Dictionary Settings In The Menu State (macOS)
--- DESCRIPTION:
--- The field of the menu state each setting of hotstrings.dictionary is kept
--- under. It reads no manifest: the rollback of a refused write restores the
--- settings with it, whatever the write broke.
--- ==============================================================================

local Choices = require("dictionary.engine.choices")

local M = {}

--- The menu-state field of a setting (settings/engine/preferences/preferences.lua).
--- @param name string A key of Choices.PATH.
--- @return string
function M.field(name) return "dictionary_" .. name end

--- The settings a menu state holds, by name; nil for one left at its manifest default.
--- @param state table
--- @return table
function M.of_state(state)
	local leaves = {}
	for name in pairs(Choices.PATH) do leaves[name] = state[M.field(name)] end
	return leaves
end

return M
