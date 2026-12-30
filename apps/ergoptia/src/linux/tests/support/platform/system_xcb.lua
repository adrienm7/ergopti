--- tests/support/platform/system_xcb.lua

--- ==============================================================================
--- MODULE: Scripted libxcb
--- DESCRIPTION:
--- Stands in for libxcb behind the real FFI: one X server with its screens and
--- windows, whose replies have the fields of the C structures and are released
--- by the caller as the C ones must be. A function the caller never declared to
--- the FFI does not exist here either.
--- ==============================================================================

local M = {}

local ffi = require("ffi")

-- The address every scripted error is given: releasing another one is a bug.
local ERROR_ADDRESS = 1

--- The connection and its screens.
local function connection_functions(library, server, seen)
	function library.xcb_connect(_, screen)
		seen.connected = seen.connected + 1
		if server.refused == "nothing" then return nil end
		screen[0] = server.screen or 0
		return { broken = server.refused == "broken" }
	end
	function library.xcb_disconnect() seen.disconnected = seen.disconnected + 1 end
	function library.xcb_connection_has_error(connection) return (connection.broken or not seen.healthy) and 1 or 0 end
	function library.xcb_get_setup() return "setup" end
	local function screen_at(iterator)
		iterator.data = server.screens[iterator.at] and { root = server.screens[iterator.at] }
		iterator.rem = #server.screens - iterator.at + 1
	end
	function library.xcb_setup_roots_iterator()
		local iterator = { at = 1 }
		screen_at(iterator)
		return iterator
	end
	function library.xcb_screen_next(iterator)
		iterator.at = iterator.at + 1
		screen_at(iterator)
	end
end

--- Builds a scripted server.
--- @param server table { screens = list of root ids, screen = the default screen's index from 0,
---   refused = "nothing"|"broken" (what a failed connection returns), windows = { [id] = { x, y, width, height } },
---   images = { [drawable] = { depth, stride, bytes = function(row, column, channel) } },
---   cdef_error = string, libraries = set of the loadable names (every name by default) }
--- @return table ffi What the caller takes for the FFI module.
--- @return table seen { loaded = names, connected, disconnected, healthy, released, replies, images }
function M.new(server)
	local seen = { loaded = {}, connected = 0, disconnected = 0, healthy = true, released = 0, replies = 0, images = {} }
	local declared = ""
	local library = {}

	--- A reply the caller has to release.
	local function reply(fields)
		seen.replies = seen.replies + 1
		return fields
	end
	--- A refusal: no reply, and an error to release.
	local function refusal(slot)
		seen.replies = seen.replies + 1
		slot[0] = ffi.cast("void *", ERROR_ADDRESS)
		return nil
	end

	connection_functions(library, server, seen)

	function library.xcb_get_geometry(_, window) return window end
	function library.xcb_get_geometry_reply(_, window, slot)
		local frame = server.windows[window]
		if not frame then return refusal(slot) end
		return reply({ width = frame[3], height = frame[4] })
	end
	function library.xcb_translate_coordinates(_, window, root, x, y) return { window = window, root = root, x = x, y = y } end
	function library.xcb_translate_coordinates_reply(_, request, slot)
		local frame = server.windows[request.window]
		if frame.closed or request.root ~= server.screens[(server.screen or 0) + 1] then return refusal(slot) end
		return reply({ dst_x = frame[1] + request.x, dst_y = frame[2] + request.y })
	end

	function library.xcb_get_image(_, format, drawable, x, y, width, height, planes)
		return { format = format, drawable = drawable, x = x, y = y, width = width, height = height, planes = planes }
	end
	function library.xcb_get_image_reply(_, request, slot)
		seen.images[#seen.images + 1] = request
		local image = server.images[request.drawable]
		if not image then return refusal(slot) end
		return reply({ depth = image.depth, image = image, request = request })
	end
	function library.xcb_get_image_data_length(answer)
		return answer.image.length or answer.image.stride * answer.request.height
	end
	function library.xcb_get_image_data(answer)
		local size = answer.image.stride * answer.request.height
		local data = ffi.new("uint8_t[?]", size)
		for at = 0, size - 1 do
			local column = at % answer.image.stride
			data[at] = answer.image.bytes(math.floor(at / answer.image.stride), math.floor(column / 4), column % 4)
		end
		return data
	end

	local known = setmetatable({}, { __index = function(_, name)
		assert(declared:find(name .. "(", 1, true), "undeclared symbol " .. name)
		return library[name]
	end })
	return setmetatable({
		cdef = function(text)
			declared = declared .. text
			if server.cdef_error then error(server.cdef_error, 0) end
			ffi.cdef(text)
		end,
		load = function(name)
			seen.loaded[#seen.loaded + 1] = name
			if server.libraries and not server.libraries[name] then error("cannot open " .. name) end
			return known
		end,
		C = setmetatable({ free = function(memory)
			assert(memory ~= nil, "released nothing")
			assert(type(memory) == "table" or tonumber(ffi.cast("uintptr_t", memory)) == ERROR_ADDRESS,
				"released memory the server never gave")
			seen.released = seen.released + 1
		end }, { __index = ffi.C }),
	}, { __index = ffi }), seen
end

return M
