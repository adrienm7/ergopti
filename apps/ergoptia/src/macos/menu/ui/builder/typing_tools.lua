--- menu/ui/builder/typing_tools.lua

--- ==============================================================================
--- MODULE: Typing Tools of the Hotstrings Menu (macOS)
--- DESCRIPTION:
--- The rows of the Hotstrings menu that act at once instead of changing a
--- setting: the windows they open, and « leave my text alone ».
--- ==============================================================================

local M = {}

--- Gives the menu the commands of these rows and the state they show.
--- @param context table { commands: table, state_getters: table }
function M.add(context)
	local COMMAND = require("settings._generated.keys").COMMAND
	local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
	local opens = require("core.ui.engine.window_opener")
	-- A search window opens while paused, as the editor does (EDD-1).
	context.commands[COMMAND.HOTSTRING_PALETTE_OPEN] = opens("hotstrings.ui.hotstring_palette")
	context.commands[COMMAND.LEARNED_WORDS_OPEN] = opens("dictionary.engine.learned_words_window")
	context.commands[COMMAND.GIF_SEARCH_OPEN] = opens("keyboard.engine.gifs.window")
	-- Its listener redraws this menu (menu/ui/init.lua).
	context.commands[COMMAND.LEAVE_TEXT_ALONE] = function()
		QuietTyping.toggle()
		return true
	end
	context.state_getters["leave_text_alone_on"] = QuietTyping.is_on
end

return M
