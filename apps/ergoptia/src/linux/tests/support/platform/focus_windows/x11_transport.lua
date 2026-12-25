--- tests/support/platform/focus_windows/x11_transport.lua

--- ==============================================================================
--- MODULE: Scripted X11 Transport (Linux tests)
--- DESCRIPTION:
--- The transport of platform.focus.x11_focus over a table of properties, for the
--- cases about what the replies mean rather than how libxcb carries them.
--- ==============================================================================

local M = {}

--- The predefined and the interned atoms the cases name.
M.ATOMS = {
	ATOM = 4, CARDINAL = 6, STRING = 31, WINDOW = 33, WM_NAME = 39, WM_CLASS = 67,
	UTF8_STRING = 300, _NET_WM_NAME = 301, _NET_WM_PID = 302, _NET_ACTIVE_WINDOW = 303, _NET_CLIENT_LIST = 304,
	_NET_CURRENT_DESKTOP = 305, _NET_WM_STATE = 306, _NET_WM_STATE_HIDDEN = 307, _NET_WM_STATE_FULLSCREEN = 308,
	_NET_WM_STATE_MAXIMIZED_VERT = 309, _NET_WM_STATE_MAXIMIZED_HORZ = 310,
}

local PREDEFINED = { ATOM = true, CARDINAL = true, STRING = true, WINDOW = true, WM_NAME = true, WM_CLASS = true }

M.ROOT = 1

--- Packs 32-bit values as the server does.
--- @param ... number
--- @return string
function M.longs(...)
	local out = {}
	for index, value in ipairs({ ... }) do
		out[index] = string.char(value % 256, math.floor(value / 256) % 256, math.floor(value / 65536) % 256,
			math.floor(value / 16777216) % 256)
	end
	return table.concat(out)
end

--- One property of 32-bit values.
--- @param type_name string
--- @param ... number
--- @return table
function M.numbers(type_name, ...)
	return { type = M.ATOMS[type_name], format = 32, bytes = M.longs(...) }
end

--- One text property.
--- @param type_name string
--- @param bytes string
--- @return table
function M.text(type_name, bytes)
	return { type = M.ATOMS[type_name], format = 8, bytes = bytes }
end

--- Builds a transport over a script the case may change at any time.
--- @param script table { windows = { [id] = { [atom name] = property } }, missing = { [atom name] = true },
---   geometry = { [id] = { x, y, w, h } }, owner, mask, pointer = { x, y }, monitors, refuse, silent, broken }
--- @return table transport
function M.new(script)
	script.connects, script.disconnects, script.interned = 0, 0, {}
	local transport = {}

	function transport.connect()
		script.connects = script.connects + 1
		if script.silent then return false end
		if script.refuse then return false, "no server" end
		return true
	end
	function transport.disconnect() script.disconnects = script.disconnects + 1 end
	function transport.healthy() return not script.broken end
	function transport.root() return M.ROOT end
	function transport.intern(name)
		script.interned[name] = (script.interned[name] or 0) + 1
		assert(not PREDEFINED[name], "a predefined atom needs no round trip")
		if script.missing and script.missing[name] ~= nil then return script.missing[name] or nil end
		return M.ATOMS[name]
	end
	function transport.property(window, atom, type_atom, max_longs)
		-- libxcb takes numbers: another value raises before anything is sent.
		assert(type(window) == "number" and type(atom) == "number" and type(type_atom) == "number", "a property is asked by numbers")
		for name, held in pairs((script.windows or {})[window] or {}) do
			if M.ATOMS[name] == atom then
				if type_atom ~= 0 and type_atom ~= held.type then return { type = held.type, format = held.format, bytes = "" } end
				return { type = held.type, format = held.format, bytes = held.bytes:sub(1, max_longs * 4) }
			end
		end
		return nil
	end
	function transport.geometry(window)
		local frame = (script.geometry or {})[window]
		if not frame then return nil end
		return frame[1], frame[2], frame[3], frame[4]
	end
	function transport.selection_owner(selection) return selection == 1 and script.owner or nil end
	function transport.client_window_mask() return script.mask end
	function transport.pointer()
		if not script.pointer then return nil end
		return script.pointer[1], script.pointer[2]
	end
	function transport.monitors() return script.monitors end
	return transport
end

return M
