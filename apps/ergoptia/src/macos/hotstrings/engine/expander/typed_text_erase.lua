--- hotstrings/engine/expander/typed_text_erase.lua

--- ==============================================================================
--- MODULE: Typed Text Erase (macOS)
--- DESCRIPTION:
--- Erases a text the user typed by hand although a hotstring produces it (the
--- strict mode of hotstrings.reminder_mode, reminder.lua): an expansion to
--- nothing, whose held-back end character is not replayed.
---
--- FEATURES & RATIONALE:
--- 1. One Backspace while the reminder is up brings the text and that character
---    back, and is consumed, so nothing before the text is lost.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local ComposedText = require("keyboard.engine.composed_text")
local LlmContext = require("ai.engine.api.context")
local text_utils = require("core.text.engine.utils")

local M = {}

local LOG = "keymap.typed_text_erase"

--- Creates the erase of one keymap.
--- @param state table The keymap state (buffer, undoable, …).
--- @param replace function The expander's perform_text_replacement.
--- @param now_ms function The clock of the undo window.
--- @return function erase (typed, tail, chars, char_len, undo_window_ms,
---   on_undone) -> erased: the text, the closing marks after it with `chars`,
---   the end character typed but not on screen yet, its code points, how long a
---   Backspace undoes the erase, and what to call when the user undoes it.
function M.new(state, replace, now_ms)
	return function(typed, tail, chars, char_len, undo_window_ms, on_undone)
		local buffer, gone = state.buffer, typed .. tail
		if buffer:sub(-#gone) ~= gone or tail:sub(-#chars) ~= chars then
			Logger.error(LOG, "Erase refused: the buffer no longer ends with the typed text.")
			return false
		end
		local on_screen = gone:sub(1, #gone - #chars)
		local buffer_before, boundary_before = buffer:sub(1, #buffer - #gone), state.start_is_word_boundary
		local erased = replace(ComposedText.count(on_screen),
			function() return 0, "", "", 0 end,
			function()
				state.buffer = buffer_before
				if state.llm_context_text ~= nil then
					LlmContext.replace_tail(state, text_utils.utf8_len(on_screen) + char_len, "")
				end
			end,
			false, false, "hotstring", "reminder", false)
		if erased ~= true then return false end
		state.undoable = state.backspace_restore_enabled == true and {
			trigger = gone, typed = "", is_private = false, buffer_after = state.buffer,
			committed_ms = now_ms(), window_ms = undo_window_ms,
			buffer_before = buffer_before, boundary_before = boundary_before == true, on_undone = on_undone,
		} or nil
		Logger.debug(LOG, "Typed text erased: %d char(s).", text_utils.utf8_len(gone))
		return true
	end
end

return M
