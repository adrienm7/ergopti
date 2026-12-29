--- gestures/engine/own_features.lua

--- ==============================================================================
--- MODULE: Actions of the Program's Own Features (Linux)
--- DESCRIPTION:
--- What an action does when it drives a feature of this program rather than the
--- system: open one of its windows, or turn one of its switches over.
--- ==============================================================================

local M = {}

--- Builds the handler that opens a window.
--- @param window string Its id in ui/apps.manifest.json.
--- @return function
local function opens(window)
	return function() return require("core.ui.ui.webview_manager").open_app(window) end
end

--- The handler of each action, by its catalog id.
M.HANDLERS = {
	hotstring_palette = opens("hotstring_palette"),
	-- Whether it is now on or off is no success or failure of the action.
	leave_text_alone = function()
		require("hotstrings.engine.matcher.quiet_typing").toggle()
		return true
	end,
}

return M
