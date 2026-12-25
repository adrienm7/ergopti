--- tests/support/platform/focus_windows/xcb_server.lua

--- ==============================================================================
--- MODULE: Scripted X Server Behind libxcb (Linux tests)
--- DESCRIPTION:
--- libxcb and libxcb-randr as Lua tables over one scripted server, with the
--- protocol's rules: typed properties, atoms made on demand, RandR monitors for
--- a client that announced version 1.5, and an error where a reply is missing.
--- ==============================================================================

local ffi = require("ffi")
local NativeLibrary = require("tests.support.platform.focus_windows.native_library")

local M = {}

-- What libxcb returns for « nothing »: a null pointer, which Lua takes for true.
local NULL = ffi.cast("void *", nil)

local PREFIXES = { "xcb_", "ergopti_xcb_" }

--- Reads a numeric version pair as one comparable number.
--- @param pair table { major, minor }
--- @return number
local function version(pair)
	return pair[1] * 1000 + pair[2]
end

--- The property reply the protocol gives: another type answers its real type
--- without a value, and offset and length count 32-bit units.
--- @param held table|nil { type, format, bytes }
--- @param request table { type, offset, length }
--- @return table reply { type, format, bytes }
local function property_reply(held, request)
	if not held then return { type = 0, format = 0, bytes = "" } end
	if request.type ~= 0 and request.type ~= held.type then return { type = held.type, format = held.format, bytes = "" } end
	local first = request.offset * 4 + 1
	return { type = held.type, format = held.format, bytes = held.bytes:sub(first, first + request.length * 4 - 1) }
end

--- The requests that read the root window and the connection.
--- @param server table
--- @param answer function (request, ctype, fields) -> function reading the reply.
--- @return table symbols
local function connection_symbols(server, answer)
	local box = server.box
	local lib = {}
	local setup = ffi.new("uint32_t[8]", { 11, 12, 13, 14, server.client_mask or 0x1fffff, 16, 17, 18 })
	-- One structure past the last screen: what an iterator run too far reads.
	local count = #server.screens
	local screens = box.lazy(function() return ffi.new(ffi.typeof("$[?]", box.type("ergopti_xcb_screen_t")), count + 1) end)

	function lib.xcb_connect(display, screen)
		server.connects = server.connects + 1
		assert(display == nil, "the display comes from the environment")
		if server.connect_null then return NULL end
		screen[0] = server.default_screen or 0
		return box.heap.own(ffi.new("uint8_t[1]"), "connection")
	end
	function lib.xcb_disconnect(connection) box.heap.release(connection) end
	function lib.xcb_connection_has_error() return server.broken or 0 end
	function lib.xcb_get_setup() return setup end
	function lib.xcb_setup_roots_iterator(asked)
		assert(asked == setup, "the screens come from the connection's setup")
		for index, root in ipairs(server.screens) do screens()[index - 1].root = root end
		screens()[count].root = 0xdead
		local first = count > 0 and screens() + 0 or nil
		return ffi.new(box.type("ergopti_xcb_screen_iterator_t"), first, count, 0)
	end
	function lib.xcb_screen_next(iterator)
		iterator.data, iterator.rem = iterator.data + 1, iterator.rem - 1
	end

	function lib.xcb_intern_atom(_, only_if_exists, length, name)
		name = name:sub(1, length)
		if not server.atoms[name] and only_if_exists == 0 then server.atoms[name] = 900 + #name end
		return { atom = server.atoms[name] or 0 }
	end
	lib.xcb_intern_atom_reply = answer("intern", "ergopti_xcb_atom_reply_t")
	function lib.xcb_get_selection_owner(_, selection) return { owner = server.owners[selection] or 0 } end
	lib.xcb_get_selection_owner_reply = answer("owner", "ergopti_xcb_selection_owner_reply_t")
	return lib
end

--- The requests that read one window.
--- @param server table
--- @param answer function As connection_symbols().
--- @param lib table Receives the symbols.
local function add_window_symbols(server, answer, lib)
	function lib.xcb_query_pointer(_, window)
		local at = server.pointer
		return { root_x = at.x, root_y = at.y, same_screen = window == at.root and 1 or 0 }
	end
	lib.xcb_query_pointer_reply = answer("pointer", "ergopti_xcb_query_pointer_reply_t")
	function lib.xcb_get_geometry(_, window)
		local frame = server.frames[window]
		return { width = frame.w, height = frame.h, x = 3, y = 4 }
	end
	lib.xcb_get_geometry_reply = answer("geometry", "ergopti_xcb_get_geometry_reply_t")
	function lib.xcb_translate_coordinates(_, source, target, x, y)
		local from, to = server.frames[source], server.frames[target]
		return { dst_x = from.x - to.x + x, dst_y = from.y - to.y + y }
	end
	lib.xcb_translate_coordinates_reply = answer("translate", "ergopti_xcb_translate_coordinates_reply_t")

	local values = {}
	function lib.xcb_get_property(_, delete, window, property, type_atom, offset, length)
		local held = (server.properties[window] or {})[property]
		if delete ~= 0 and held then server.properties[window][property] = nil end
		return property_reply(held, { type = type_atom, offset = offset, length = length })
	end
	local read = answer("property", "ergopti_xcb_property_reply_t")
	function lib.xcb_get_property_reply(connection, cookie, slot)
		local reply = read(connection, { type = cookie.type, format = cookie.format }, slot)
		values[#values + 1] = { reply = reply, bytes = cookie.bytes }
		return reply
	end
	local function value_of(reply)
		for _, value in ipairs(values) do if value.reply == reply then return value.bytes end end
		error("no such property reply", 0)
	end
	function lib.xcb_get_property_value(reply) return ffi.cast("const char *", value_of(reply)) end
	function lib.xcb_get_property_value_length(reply) return #value_of(reply) end
end

--- libxcb-randr over the same server.
--- @param server table
--- @param answer function As connection_symbols().
--- @return table symbols
local function randr_symbols(server, answer)
	local box, lib = server.box, {}
	function lib.xcb_randr_query_version(_, major, minor)
		server.announced = { major, minor }
		return { major_version = server.randr[1], minor_version = server.randr[2] }
	end
	lib.xcb_randr_query_version_reply = answer("randr version", "ergopti_xcb_randr_query_version_reply_t")
	function lib.xcb_randr_get_monitors(_, window, get_active)
		assert(version(server.announced) >= version({ 1, 5 }), "monitors are for a client that announced 1.5")
		assert(window == server.monitors_of, "the monitors belong to the root window")
		assert(get_active == 1, "only the active monitors are asked for, as a protocol boolean")
		return { nMonitors = #server.monitors }
	end
	lib.xcb_randr_get_monitors_reply = answer("monitors", "ergopti_xcb_randr_get_monitors_reply_t")
	function lib.xcb_randr_get_monitors_monitors_iterator()
		local count = #server.monitors
		server.info = ffi.new(ffi.typeof("$[?]", box.type("ergopti_xcb_randr_monitor_info_t")), count + 1)
		for index, monitor in ipairs(server.monitors) do
			for field, value in pairs(monitor) do server.info[index - 1][field] = value end
		end
		return ffi.new(box.type("ergopti_xcb_randr_monitor_info_iterator_t"), server.info + 0, count, 0)
	end
	function lib.xcb_randr_monitor_info_next(iterator)
		iterator.data, iterator.rem = iterator.data + 1, iterator.rem - 1
	end
	return lib
end

--- Builds a scripted server and the libraries that reach it.
--- @param server table { screens, atoms, owners, pointer, frames, properties, randr, monitors, monitors_of,
---   failing = { [request] = true | "silent" } }; every field may be changed later.
--- @return table server With box (the FFI stand-in), connects and libraries.
function M.new(server)
	for _, field in ipairs({ "atoms", "owners", "frames", "properties", "monitors", "failing" }) do
		server[field] = server[field] or {}
	end
	server.screens, server.randr, server.connects = server.screens or { 1 }, server.randr or { 1, 5 }, 0
	local libraries = {}
	local box = NativeLibrary.new(PREFIXES, libraries)
	server.box, server.libraries = box, libraries
	function box.lazy(build)
		local value
		return function() value = value or build(); return value end
	end

	--- The reply half of a request: NULL and an error for a refused one, NULL alone on a dead connection.
	local function answer(request, ctype)
		return function(_, cookie, slot)
			local failing = server.failing[request]
			if failing ~= nil then
				if failing ~= "silent" then slot[0] = box.heap.own(ffi.new("uint8_t[32]"), request .. " error") end
				return ffi.cast(ffi.typeof("$ *", box.type(ctype)), nil)
			end
			return ffi.cast(ffi.typeof("$ *", box.type(ctype)), box.heap.own(ffi.new(box.type(ctype), cookie), request .. " reply"))
		end
	end

	libraries.xcb = connection_symbols(server, answer)
	add_window_symbols(server, answer, libraries.xcb)
	libraries["xcb-randr"] = randr_symbols(server, answer)
	return server
end

return M
