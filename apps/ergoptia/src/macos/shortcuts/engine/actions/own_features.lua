--- shortcuts/engine/actions/own_features.lua

--- ==============================================================================
--- MODULE: Actions of the Program's Own Features (macOS)
--- DESCRIPTION:
--- What an action does when it drives a feature of this program rather than the
--- system: open one of its windows, or turn one of its switches over.
--- ==============================================================================

local M = {}

local opens = require("core.ui.engine.window_opener")

--- The handler of a change of the emulated layout, which says itself what it did.
local function switches(request)
	return function() return require("layouts.engine.emulation.switch").run(request) end
end

--- The handler of each action, by its catalog id.
M.HANDLERS = {
	hotstring_palette = opens("hotstrings.ui.hotstring_palette"),
	emoji_picker = opens("keyboard.ui.emoji_picker"),
	learned_words = opens("dictionary.engine.learned_words_window"),
	widgets = opens("widgets.ui.window"),
	widgets_toggle = function() return require("widgets.ui.window").toggle() end,
	gif_search = opens("keyboard.engine.gifs.window"),
	clipboard_history = opens("clipboard.ui.clipboard_history"),
	emulated_layout_next = switches("next"),
	emulated_layout_previous = switches("previous"),
	emulated_layout_last = switches("last"),
	leave_text_alone = function() require("hotstrings.engine.matcher.quiet_typing").toggle() end,
}

return M
