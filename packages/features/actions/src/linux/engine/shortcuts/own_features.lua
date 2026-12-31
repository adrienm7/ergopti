--- shortcuts/engine/actions/own_features.lua

--- ==============================================================================
--- MODULE: Actions of the Program's Own Features (Linux)
--- DESCRIPTION:
--- What an action does when it drives a feature of this program rather than the
--- system: open one of its windows, or turn one of its switches over.
--- ==============================================================================

local M = {}

--- The handler of a change of the emulated layout, which says itself what it did.
local function switches(request)
	return function() return require("layouts.engine.emulation.switch").run(request) end
end

--- The handler of each action, by its catalog id.
--- @param open_window function (window id of ui/apps.manifest.json, what it shows first or nil) -> boolean
--- @return table
function M.handlers(open_window)
	return {
		hotstring_palette = function() return open_window("hotstring_palette") end,
		emoji_picker = function() return open_window("emoji_picker") end,
		learned_words = function() return open_window("learned_words") end,
		widgets = function() return open_window("widgets") end,
		widgets_toggle = function()
			return require("widgets.engine.widget_service").toggle(function(target) return open_window("widgets", target) end, "hidden")
		end,
		gif_search = function() return open_window("gif_search") end,
		clipboard_history = function() return open_window("clipboard_history") end,
		emulated_layout_next = switches("next"),
		emulated_layout_previous = switches("previous"),
		emulated_layout_last = switches("last"),
		-- Whether it is now on or off is no success or failure of the action.
		leave_text_alone = function()
			require("hotstrings.engine.matcher.quiet_typing").toggle()
			return true
		end,
	}
end

return M
