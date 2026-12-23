--- hotstrings/ui/hotstring_editor/opening.lua

--- ==============================================================================
--- MODULE: Shortcut of the Hotstring Editor (macOS)
--- DESCRIPTION:
--- The shortcut `open_hotstrings_editor` starts a new hotstring with the text
--- selected when it was pressed, the word at the caret or the last word typed.
---
--- FEATURES & RATIONALE:
--- 1. The shortcut's rule is the one of the Linux driver
---    (_shared/hotstrings/engine/catalogue/selected_text.lua).
--- 2. The driver's boot registers it with ui/window_toggle, which knows no page.
--- ==============================================================================

local M = {}

--- Runs the shortcut that opens the editor.
--- @param toggle function The window toggle, run when no text is selected.
--- @return boolean accepted
function M.open_from_shortcut(toggle)
	local Editor = require("hotstrings.ui.hotstring_editor")
	return require("hotstrings.engine.catalogue.selected_text").open_from_shortcut({
		in_editor = function()
			local view = Editor.window()
			return view ~= nil and require("core.ui.ui.builder").is_window_focused(view)
		end,
		is_open = Editor.is_open,
		capture = require("hotstrings.adapters.editor_selection").capture,
		typed_word = require("hotstrings.engine.expander").last_typed_word,
		open = Editor.open_with_intent,
		toggle = toggle,
	})
end

return M
