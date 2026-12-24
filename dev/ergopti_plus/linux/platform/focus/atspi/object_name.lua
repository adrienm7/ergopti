--- platform/focus/atspi/object_name.lua

--- ==============================================================================
--- MODULE: Native AT-SPI Object Name
--- DESCRIPTION:
--- Copies the name of one accessible object inside the isolated helpers. A
--- top-level frame's name is its window title. libatspi stores the name a name
--- event carries before it calls the listener, so reading it from that listener
--- asks the application nothing.
--- ==============================================================================

local M = {}
local ok_ffi, ffi = pcall(require, "ffi")
if not ok_ffi then return M end
local ok_cdef = pcall(ffi.cdef, [[
	char *atspi_accessible_get_name(void *obj, void **error);
	void g_free(void *mem);
	void g_error_free(void *error);
]])
local ok_atspi, atspi = pcall(ffi.load, "libatspi.so.0")
local ok_glib, glib = pcall(ffi.load, "libglib-2.0.so.0")
if not ok_cdef or not ok_atspi or not ok_glib then return M end

--- Copies the name of a retained object.
--- @param node cdata Retained AtspiAccessible native reference.
--- @return string|nil name "" for an object without a name, nil when unread.
function M.read(node)
	local error_slot = ffi.new("void *[1]")
	local name = atspi.atspi_accessible_get_name(node, error_slot)
	if error_slot[0] ~= nil then
		glib.g_error_free(error_slot[0])
		return nil
	end
	if name == nil then return "" end
	local copied = ffi.string(name)
	glib.g_free(name)
	return copied
end

return M
