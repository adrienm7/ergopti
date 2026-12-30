--- platform/focus/atspi/paste_watch.lua

--- ==============================================================================
--- MODULE: Whether the Focused Field Took a Paste
--- DESCRIPTION:
--- GNOME's Wayland has no protocol that says when an application read the
--- clipboard, so a paste held the keyboard for a fixed delay there. The focused
--- field tells it another way: its caret jumps over the pasted characters. The
--- resident focus worker already listens to that caret; this module compares its
--- offsets, and reads no text.
---
--- FEATURES & RATIONALE:
--- 1. The caret must reach its lowest offset since the paste was announced plus
---    the pasted length. The Backspaces of an expansion that are still on their
---    way only lower it, so they can never pass for the paste.
--- 2. GNOME gives the clipboard to the focused window alone, so the session's
---    writer takes the focus for a moment before each paste. The caret of the
---    field that gets it back is then unknown: it is asked once, and only while
---    a paste is awaited. Asked too late, it is already after the text and
---    never moves far enough.
--- 3. Silence is no answer. A field that reports no caret, replaces a selection
---    or starts a new paragraph never reaches the offset, and the paste keeps
---    its fixed delay.
--- ==============================================================================

local M = {}

--- @param read_caret function fn() -> integer|nil: asks the focused field its caret offset.
--- @param report function Called with the paste's number once, when the field took it.
--- @return table watch { announce, moved, focused, forget }
function M.new(read_caret, report)
	local caret, paste = nil, nil
	local watch = {}

	--- A paste is about to be sent to the focused field.
	--- @param number integer Names the paste in the report.
	--- @param length integer Characters it inserts.
	function watch.announce(number, length)
		caret = caret or read_caret()
		paste = { number = number, length = length, lowest = caret }
	end

	--- The focused field's caret moved.
	--- @param offset integer Characters before it.
	function watch.moved(offset)
		caret = offset
		if not paste then return end
		if not paste.lowest or offset < paste.lowest then paste.lowest = offset end
		if offset >= paste.lowest + paste.length then
			local number = paste.number
			paste = nil
			report(number)
		end
	end

	--- A field was found after a focus change.
	function watch.focused()
		if not paste or caret then return end
		local offset = read_caret()
		if offset then watch.moved(offset) end
	end

	--- Another field may have the focus: the caret of the last one is not its.
	function watch.forget()
		caret = nil
		if paste then paste.lowest = nil end
	end

	return watch
end

return M
