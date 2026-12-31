--- hotstrings/ui/menu/editor_choices.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Choices
--- DESCRIPTION:
--- Keeps in config.toml what the user chooses inside the page of the personal
--- hotstrings: its display, and whether its form stands beside the list.
---
--- FEATURES & RATIONALE:
--- 1. The page tells each choice (`save_pref`) and the editor's window holds it for
---    its own life only: nothing wrote it, so each start of the app lost it.
--- 2. The saved state is the one the menu already owns, written by the menu's own
---    transaction: a refused write puts the former choice back everywhere.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "menu.hotstrings.editor_choices"

-- The page's name of each choice, and the state key that config.toml keeps.
local STATE_KEYS = {
	view            = "custom_editor_view",
	side_form       = "custom_editor_side_form",
	auto_close      = "custom_close_on_add",
	default_section = "custom_default_section",
}

--- Keeps one choice made in the page.
--- @param state table The menu's state.
--- @param change table The page's message: `key` and `value`, already checked by the window.
--- @param save function Writes the state; true once it is on disk.
--- @return boolean kept True when config.toml holds the choice.
function M.keep(state, change, save)
	local key = STATE_KEYS[change.key]
	if not key then
		Logger.error(LOG, "The editor's page chose \"%s\", which no setting keeps.", tostring(change.key))
		return false
	end
	state[key] = change.value
	return save() == true
end

--- Connects the page's window to the menu.
--- @param editor table The window's module, or a stand-in without some of its functions.
--- @param state table The menu's state.
--- @param save function Writes the state; true once it is on disk.
--- @param redraw function Draws the menu again.
function M.connect(editor, state, save, redraw)
	local callbacks = {
		set_update_menu = redraw,
		set_update_pref = function(change) return M.keep(state, change, save) end,
	}
	for name, callback in pairs(callbacks) do
		if type(editor[name]) == "function" then
			-- The app starts without its editor rather than not at all.
			local ok, err = pcall(editor[name], callback)
			if not ok then Logger.error(LOG, "The editor refused %s: %s.", name, tostring(err)) end
		end
	end
end

return M
