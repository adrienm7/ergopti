--- tests/support/platform/input/synthetic_input/x11_double.lua

--- ==============================================================================
--- MODULE: X Server Double
--- DESCRIPTION:
--- The libX11 calls the clipboard owner and the owner's timestamp make, over a
--- server the case scripts: atoms, one CLIPBOARD owner, windows, properties and
--- a queue of events.
--- ==============================================================================

local M = {}

local real = require("ffi")

M.SONAME = "x11-double"
M.ROOT, M.WINDOW, M.CONNECTION = 77, 4194305, 5
-- The ids the server gives this client: its base, and a mask of 21 bits.
M.ID_BASE, M.ID_MASK = 4194304, 2097151

--- The value of an X property as the case reads it.
--- @param format integer 8 or 32.
--- @param data string|cdata|nil
--- @param count integer
--- @return string|table
local function property_value(format, data, count)
	if format == 8 then
		if data == nil then assert(count == 0, "no byte to read"); return "" end
		return type(data) == "string" and data:sub(1, count) or real.string(data, count)
	end
	local longs, values = real.cast("const long *", data), {}
	for index = 0, count - 1 do values[index + 1] = tonumber(longs[index]) end
	return values
end

--- Adds what only the clipboard owner calls: requests, answers and events.
--- @param x11 table
--- @param server table
local function add_owner_calls(x11, server)
	function x11.XSetErrorHandler(handler) server.error_handler = handler end
	function x11.XSelectInput(_, window, mask) server.selected[#server.selected + 1] = { tonumber(window), mask } end
	function x11.XChangeProperty(_, window, property, kind, format, mode, data, count)
		server.changes[#server.changes + 1] = { window = tonumber(window), property = server.name(property), kind = server.name(kind),
			format = format, mode = mode, value = property_value(format, data, count) }
	end
	function x11.XNextEvent(_, event)
		local next_event = table.remove(server.events, 1)
		if next_event == nil then error("the owner waits for an event that never comes", 0) end
		real.fill(event, real.sizeof("ErgoptiOwnerEvent"))
		if type(next_event) == "function" then next_event = next_event() end
		local record = real.cast(next_event.record .. " *", event)
		for name, value in pairs(next_event.fields) do record.type = next_event.type; record[name] = value end
		record.type = next_event.type
	end
	function x11.XSendEvent(_, window, propagate, mask, event)
		local reply = real.cast("ErgoptiOwnerNotify *", event)
		server.sent[#server.sent + 1] = { window = tonumber(window), propagate = propagate, mask = mask, type = reply.type,
			send_event = reply.send_event, requestor = tonumber(reply.requestor), selection = server.name(reply.selection),
			target = server.name(reply.target), property = server.name(reply.property), time = tonumber(reply.time) }
	end
	function x11.XMaxRequestSize() return real.new("long", server.request_words) end
	function x11.XConnectionNumber() return M.CONNECTION end
	function x11.XGetInputFocus(_, focus) focus[0] = server.focus; server.focus_reads = server.focus_reads + 1 end
end

--- Adds what only the timestamp reader calls: one conversion and its property.
--- @param x11 table
--- @param server table
local function add_stamp_calls(x11, server)
	function x11.XCloseDisplay() server.closes = server.closes + 1 end
	function x11.XDestroyWindow(_, window) server.destroyed = tonumber(window) end
	function x11.XConvertSelection(_, selection, target, property, window, time)
		server.converted = { server.name(selection), server.name(target), server.name(property), tonumber(window), time }
	end
	function x11.XCheckTypedWindowEvent(_, window, kind, event)
		assert(tonumber(window) == M.WINDOW and kind == 31, "the reader waits for its own answer")
		server.polls = server.polls + 1
		if server.polls <= server.silent_polls then return 0 end
		real.cast("ErgoptiSelectionStampNotify *", event).property = server.answer_property
		return 1
	end
	function x11.XGetWindowProperty(_, window, property, offset, length, delete, kind, _, format, count, _, data)
		server.read = { tonumber(window), tonumber(property), offset, length, delete, kind }
		if server.no_data then return server.read_status end
		server.buffer = real.new("unsigned long[1]", server.stamp)
		format[0], count[0], data[0] = server.stamp_format, server.stamp_count, real.cast("unsigned char *", server.buffer)
		return server.read_status
	end
	function x11.XFree(pointer)
		assert(real.cast("void *", pointer) == real.cast("void *", server.buffer), "the exact property is freed")
		server.frees = server.frees + 1
	end
end

--- A scripted X server.
--- @param changes table|nil Fields replaced for the case.
--- @return table server; server.library(world) answers its libX11.
function M.new(changes)
	local server = { atoms = {}, names = {}, next_atom = 300, owner = 0, changes = {}, sent = {}, selected = {}, events = {},
		flushes = 0, focus = 0, focus_reads = 0, request_words = 106, closes = 0, polls = 0, silent_polls = 0,
		answer_property = 1, read_status = 0, stamp = 4242, stamp_format = 32, stamp_count = 1, frees = 0,
		id_base = M.ID_BASE, id_mask = M.ID_MASK, connection = M.CONNECTION }
	for name, value in pairs(changes or {}) do server[name] = value end
	-- Atoms the protocol fixes (Xatom.h), and None.
	for id, name in pairs({ [0] = "None", [4] = "ATOM", [19] = "INTEGER" }) do server.names[id] = name end
	function server.name(atom) return server.names[tonumber(atom)] end
	function server.atom(name)
		if not server.atoms[name] then
			server.next_atom = server.next_atom + 1
			server.atoms[name], server.names[server.next_atom] = server.next_atom, name
		end
		return server.atoms[name]
	end
	function server.library()
		local x11 = {}
		function x11.XOpenDisplay(name)
			assert(name == nil, "the session's own display")
			if server.no_display then return real.cast("struct _XDisplay *", 0) end
			if not server.records then return real.cast("struct _XDisplay *", 8) end
			server.record = real.new("ErgoptiOwnerDisplay[1]")
			server.record[0].fd, server.record[0].resource_base = server.connection, server.id_base
			server.record[0].resource_mask = server.id_mask
			return real.cast("struct _XDisplay *", server.record)
		end
		function x11.XDefaultRootWindow() return real.new("unsigned long", M.ROOT) end
		function x11.XInternAtom(_, name, only_if_exists)
			assert(only_if_exists == 0, "an atom is made when it is missing")
			return real.new("unsigned long", server.atom(name))
		end
		function x11.XCreateSimpleWindow(_, parent, ...)
			server.created = { tonumber(parent), ... }
			return real.new("unsigned long", server.window or M.WINDOW)
		end
		function x11.XFlush() server.flushes = server.flushes + 1 end
		function x11.XGetSelectionOwner(_, selection)
			assert(server.name(selection) == "CLIPBOARD", "the clipboard's owner")
			return real.new("unsigned long", server.owner)
		end
		function x11.XSetSelectionOwner(_, selection, window, time)
			server.acquired = { server.name(selection), tonumber(window), tonumber(time) }
			if not server.refuses_owner then server.owner = tonumber(window) end
		end
		add_owner_calls(x11, server)
		add_stamp_calls(x11, server)
		return x11
	end
	return server
end

return M
