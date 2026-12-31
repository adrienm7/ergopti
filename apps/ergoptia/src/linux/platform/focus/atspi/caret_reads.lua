--- platform/focus/atspi/caret_reads.lua

--- ==============================================================================
--- MODULE: Caret Reads Of A Field (Linux)
--- DESCRIPTION:
--- The offsets and the boxes a field gives about its caret and its selection through
--- libatspi, for the native reads of atspi_focus.lua. Never its text, so the resident
--- privacy worker may ask them.
--- ==============================================================================

local M = {}

-- AtspiCoordType: coordinates relative to the screen.
local ATSPI_COORD_TYPE_SCREEN = 0 -- system-api: atspi-constants.h

--- Adds caret_offset, selection_length and caret_boxes to the native reads.
--- @param backend table The reads of atspi_focus.lua.
--- @param native table { atspi, ffi, glib, gobject, release_error }
function M.add(backend, native)
	local atspi, ffi, glib, gobject, release_error = native.atspi, native.ffi, native.glib, native.gobject, native.release_error
	--- Returns two results of `read` over a node's text interface, nil when it has none.
	local function with_text(node, read)
		local text_object = atspi.atspi_accessible_get_text_iface(node)
		if text_object == nil then return nil end
		local called, first, second = pcall(read, text_object, ffi.new("void *[1]"))
		gobject.g_object_unref(text_object)
		if called then return first, second end
	end
	local function caret_offset(text_object, slot)
		local offset = tonumber(atspi.atspi_text_get_caret_offset(text_object, slot))
		return not release_error(slot) and offset and offset >= 0 and offset or nil
	end
	function backend.caret_offset(node) return (with_text(node, caret_offset)) end
	function backend.selection_length(node)
		return (with_text(node, function(text_object, slot)
			local count = tonumber(atspi.atspi_text_get_n_selections(text_object, slot))
			if release_error(slot) or count == nil or count < 0 then return nil end
			if count == 0 then return 0 end
			local found = atspi.atspi_text_get_selection(text_object, 0, slot)
			local failed = release_error(slot)
			if found == nil then return nil end
			local first, last = tonumber(found.start_offset), tonumber(found.end_offset)
			glib.g_free(found)
			return not failed and first >= 0 and last >= first and last - first or nil
		end))
	end
	-- Geometry only, never text: the boxes of the characters after and before
	-- the caret, in screen coordinates (ATSPI_COORD_TYPE_SCREEN).
	function backend.caret_boxes(node)
		return with_text(node, function(text_object, slot)
			local offset = caret_offset(text_object, slot)
			if not offset then return nil end
			local function box(at)
				if at < 0 then return nil end
				local found = atspi.atspi_text_get_character_extents(text_object, at, ATSPI_COORD_TYPE_SCREEN, slot)
				local failed = release_error(slot)
				if found == nil then return nil end
				local rect = { x = tonumber(found.x), y = tonumber(found.y), w = tonumber(found.width), h = tonumber(found.height) }
				glib.g_free(found)
				return not failed and rect or nil
			end
			return box(offset), box(offset - 1)
		end)
	end
end

return M
