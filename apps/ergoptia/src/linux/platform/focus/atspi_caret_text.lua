--- platform/focus/atspi_caret_text.lua

--- ==============================================================================
--- MODULE: AT-SPI Text at the Caret (Linux)
--- DESCRIPTION:
--- The text on both sides of the caret of the focused field, on both sides of the
--- cold helper's pipe: the helper reads it from the native field, the daemon
--- admits what the helper answered. Only an explicit action asks for it, once
--- the field has said that nothing is selected.
---
--- FEATURES & RATIONALE:
--- 1. Bounded: at most `limit` characters on each side, whatever the document.
--- 2. The caret is read again after the text: one that moved meanwhile answers
---    nothing.
--- 3. The resident focus worker never calls this: it reads no text.
--- ==============================================================================

local M = {}

--- Reads the text at the caret of a native field. Runs in the bounded helper only.
--- @param native table { atspi, ffi, glib, gobject, release_error } of atspi_focus.
--- @param node userdata The focused accessible.
--- @param limit number Characters on each side.
--- @return table|nil around { before, after, cut_before, cut_after }
function M.read(native, node, limit)
	local atspi, ffi = native.atspi, native.ffi
	local text_object = atspi.atspi_accessible_get_text_iface(node)
	if text_object == nil then return nil end
	local slot = ffi.new("void *[1]")
	local function number(read)
		local value = tonumber(read(text_object, slot))
		if native.release_error(slot) or value == nil or value < 0 then error("caret unavailable") end
		return value
	end
	local function text(first, last)
		if first >= last then return "" end
		local pointer = atspi.atspi_text_get_text(text_object, first, last, slot)
		local failed = native.release_error(slot)
		if pointer == nil then error("caret text unavailable") end
		local value = ffi.string(pointer)
		native.glib.g_free(pointer)
		if failed then error("caret text unavailable") end
		return value
	end
	local called, around = pcall(function()
		local caret, count = number(atspi.atspi_text_get_caret_offset), number(atspi.atspi_text_get_character_count)
		local first, last = math.max(0, caret - limit), math.min(count, caret + limit)
		local result = { before = text(first, caret), after = text(caret, last), cut_before = first > 0, cut_after = last < count }
		return number(atspi.atspi_text_get_caret_offset) == caret and result or nil
	end)
	native.gobject.g_object_unref(text_object)
	return called and around or nil
end

--- Admits the text at the caret a helper answered.
--- @param around any
--- @return table|nil around { before, after, cut_before, cut_after }
function M.admit(around)
	if type(around) ~= "table" or type(around.before) ~= "string" or type(around.after) ~= "string" then return nil end
	return { before = around.before, after = around.after, cut_before = around.cut_before == true,
		cut_after = around.cut_after == true }
end

return M
