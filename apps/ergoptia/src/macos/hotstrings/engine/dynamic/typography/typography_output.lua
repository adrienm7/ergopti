--- hotstrings/engine/dynamic/typography/typography_output.lua

--- ==============================================================================
--- MODULE: Typography Output (macOS)
--- DESCRIPTION:
--- Asks the shared layer (hotstrings/engine/dynamic/typography/layer.lua) for the edit of
--- the character just typed and has the keymap's expander send it. The keymap asks last,
--- when no hotstring, repeat or dictionary correction took the character.
--- ==============================================================================

local text_utils = require("core.text.engine.utils")
local km_utils = require("hotstrings.engine.expander.utils")
local LlmContext = require("ai.engine.api.context")
local Layer = require("hotstrings.engine.dynamic.typography.layer")

local M = {}

--- The display name of the application in front, as the excluded lists name it.
local function front_application()
	local _, name = require("platform.input.text_sender").focusedAppIdentity()
	return name
end

--- Types the typographic form of the character just typed.
--- @param state table The keymap's core state; its buffer ends with `chars`.
--- @param chars string The character, not on screen yet.
--- @param send function(edit, chars) -> boolean The expander's sender (apply_typography).
--- @param quiet boolean True in a field nobody could read, which may hold a password,
---   and where only the user's own hotstrings run.
--- @return boolean consumed Whether the key is consumed, its edit sent.
function M.try(state, chars, send, quiet)
	if quiet then
		Layer.forget()
		return false
	end
	local edit = Layer.typed(chars, {
		before = function() return state.buffer:sub(1, #state.buffer - #chars) end,
		before_is_empty = #state.buffer <= #chars,
		start_known = state.start_is_word_boundary == true,
		application = front_application,
	})
	return edit ~= nil and send(edit, chars)
end

--- Sends an edit as an immediate hotstring; the key typed is held back, not yet
--- on screen.
--- @param state table The keymap's core state.
--- @param ports table { replace = the expander's perform_text_replacement,
---   remember_undo = its Backspace record }.
--- @param edit table { erase, insert, undoable, opens_word }: the layer's answer.
--- @param chars string The character typed, the end of `edit.erase` and of the buffer.
--- @return boolean fired
function M.send(state, ports, edit, chars)
	-- After an idle reset the edit may reach further back than the buffer.
	local buffer_before = state.buffer:sub(1, math.max(0, #state.buffer - #edit.erase))
	local boundary_before = state.start_is_word_boundary
	local typed = text_utils.utf8_len(chars)
	local deletes = text_utils.utf8_len(edit.erase) - typed
	local applied = ports.replace(deletes,
		function() return km_utils.emit_text(edit.insert) end,
		function()
			state.buffer = buffer_before .. edit.insert
			if state.llm_context_text ~= nil then LlmContext.replace_tail(state, deletes + typed, edit.insert) end
		end,
		false, false, "hotstring", "typography", false)
	if applied ~= true then return false end
	ports.remember_undo(edit.undoable, edit.erase, edit.insert, nil, false, true, buffer_before, boundary_before)
	if edit.opens_word then
		Layer.hold(state.buffer)
		state.buffer, state.start_is_word_boundary, state.start_is_line_start = "", true, false
		if state.undoable then state.undoable.buffer_after = "" end
	end
	return true
end

return M
