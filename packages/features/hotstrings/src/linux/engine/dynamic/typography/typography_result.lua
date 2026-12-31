--- hotstrings/engine/dynamic/typography/typography_result.lua

--- ==============================================================================
--- MODULE: Typography Result (Linux)
--- DESCRIPTION:
--- Turns the typographic edit of the character just typed into a match result
--- the daemon commits like any hotstring: same burst, ledger and Backspace undo.
--- The rules are the shared layer's (hotstrings/engine/dynamic/typography/layer.lua).
--- ==============================================================================

local M = {}

local Layer = require("hotstrings.engine.dynamic.typography.layer")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
-- The ledger's name for these edits, beside the dictionary's corrections.
local CATEGORY, SECTION = "autocorrection", "typography"

--- Counts code points.
local function codepoints(text)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	return count
end

--- The result of the character just typed, asked when nothing else took it.
--- @param ch string The character, already in the engine's buffer.
--- @param engine table The hotstring engine.
--- @param app_id string|nil The application in front.
--- @param field_admitted boolean Whether the field is known not to be a password:
---   an unread one gets plain hotstrings only.
--- @return table|nil result
function M.of(ch, engine, app_id, field_admitted)
	if not Layer.is_on() then return nil end
	-- Nor while the text is left alone, nor where only the user's own hotstrings run
	-- (hotstrings.personal_only_apps).
	if not field_admitted or QuietTyping.is_on()
		or require("hotstrings.engine.catalogue.language_settings").personal_only() then
		Layer.forget()
		return nil
	end
	local edit = Layer.typed(ch, {
		before = function()
			local buffer = engine:current_buffer()
			return buffer:sub(1, #buffer - #ch)
		end,
		before_is_empty = engine:buffer_length() <= codepoints(ch),
		start_known = engine:buffer_starts_at_word_boundary(),
		application = function() return app_id end,
	})
	if edit == nil then return nil end
	return {
		trigger = edit.erase, typed_trigger = edit.erase, replacement = edit.insert,
		backspace_count = codepoints(edit.erase), end_char = false, consume_terminator = false,
		is_private = false, group = CATEGORY, section = SECTION,
		-- After « and its space a word starts: the matcher forgets them as it does a
		-- final output, and the layer keeps them (expander/commit_followup.lua).
		final_result = edit.opens_word,
		-- A conversion taken back is no expansion: Backspace deletes a character.
		no_undo = not edit.undoable,
	}
end

return M
