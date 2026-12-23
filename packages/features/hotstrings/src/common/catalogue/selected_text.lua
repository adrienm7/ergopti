--- _shared/hotstrings/engine/catalogue/selected_text.lua

--- ==============================================================================
--- MODULE: Selected Text of a New Hotstring (shared by macOS and Linux)
--- DESCRIPTION:
--- The shortcut `open_hotstrings_editor` starts a new hotstring with the text
--- selected when it was pressed, else with the word at the caret
--- (caret_word.lua), else with the last word typed (typed_word.lua). This module holds the rule both Lua drivers
--- follow; the reading of the selection is each driver's own
--- (hotstrings/adapters/editor_selection.lua). The Windows driver mirrors it in
--- hotstrings/ui/hotstring_editor_shortcut.ahk.
---
--- FEATURES & RATIONALE:
--- 1. From the editor itself the shortcut closes it and reads nothing.
--- 2. The selection is read before the editor takes the focus. With no text from
---    any of the three it opens an empty form, or toggles an editor already open.
--- 3. A text over the limit is refused, never cut: the page says so.
--- 4. The text never reaches the log.
--- ==============================================================================

local M = {}

--- Runs the shortcut that opens the editor.
--- @param ports table { in_editor = fn() -> boolean, is_open = fn() -> boolean, toggle = fn() -> any,
---   capture = fn(done), typed_word = fn() -> string|nil, open = fn(intent) -> any }
--- @return any result The toggle's or the opening's, true while the text is awaited.
function M.open_from_shortcut(ports)
	if ports.in_editor() then return ports.toggle() end
	-- Asked before the wait for the field: what is typed meanwhile is not it.
	local typed = ports.typed_word()
	local result = true
	ports.capture(function(text, too_long, source)
		if not text and not too_long and typed then text, source = typed, "typed" end
		if text or too_long then
			result = ports.open({ kind = "create", trigger = "", output = text or "", source = source or "selection",
				too_long = too_long })
		elseif ports.is_open() then
			result = ports.toggle()
		else
			result = ports.open({ kind = "create", trigger = "", output = "", source = "none" })
		end
	end)
	return result
end

--- Builds the receiver of one capture: it judges the first answer and ignores
--- the others.
--- @param options table { max_chars = integer, length = fn(text) -> integer|nil (nil for
---   invalid UTF-8), report = fn(outcome, how) (for the log),
---   done = fn(text|nil, too_long|nil, source|nil) (source "word" for the word at the caret) }
--- @return function receive fn(text|nil, how, too_long|nil)
--- @return function is_waiting fn() -> boolean
--- @return function receive_word fn(around|nil, how): nothing is selected, and
---   `around` is the text at the caret (caret_word.lua) when the field gave it
function M.receiver(options)
	local waiting = true
	local function receive(text, how, too_long)
		if not waiting then return end
		waiting = false
		local length = type(text) == "string" and text:find("%S") and options.length(text) or nil
		too_long = too_long or (length ~= nil and length > options.max_chars) or nil
		if too_long or not length then text = nil end
		options.report(too_long and "too_long" or (text and "text" or "none"), how)
		options.done(text, too_long)
	end
	local function receive_word(around, how)
		if not waiting then return end
		local word = around and require("hotstrings.engine.catalogue.caret_word").find(around) or nil
		if not word then return receive(nil, how) end
		waiting = false
		options.report("word", how)
		options.done(word, nil, "word")
	end
	return receive, function() return waiting end, receive_word
end

return M
