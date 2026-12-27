--- tests/unit/gestures/engine/actions/window_switch_packets.lua

--- ==============================================================================
--- MODULE: Window Switch Stand-in Snapshots
--- DESCRIPTION:
--- The X11 snapshot the worker prints for a desktop of two displays: window 101
--- active on the left, window 102 the one under the pointer on the right.
--- ==============================================================================

local M = {}

local function window(id, x)
	return "window " .. id .. "\nWINDOW=" .. id .. "\nX=" .. x .. "\nY=100\nWIDTH=500\nHEIGHT=400\n"
		.. "SCREEN=0\nDESKTOP=0\nELIGIBLE=1\nend_window\n"
end

--- A snapshot of the desktop.
--- @param spec table|nil `active` and `outputs` override the captured values.
--- @return string packet
function M.build(spec)
	spec = spec or {}
	local active = tostring(spec.active or 101)
	return "source\nROOT=100\npointer\nX=1500\nY=200\nSCREEN=0\nWINDOW=101\nmonitors\nMonitors: 2\n"
		.. " 0: +*LEFT 1000/300x800/240+0+0 LEFT\n 1: +RIGHT 1000/300x800/240+1000+0 " .. (spec.outputs or "RIGHT")
		.. "\nactive\n" .. active .. "\nfocus\n" .. active .. "\n100\nend_focus\ndesktop\n0\nstacking\n101, 102, 103\n"
		.. window(101, 100) .. window(102, 1100) .. window(103, 100) .. "end_snapshot\n"
end

--- The snapshot before the switch.
M.INITIAL = M.build()
--- The snapshot once window 102 holds the focus.
M.FINAL = M.build({ active = 102 })

--- A snapshot of exactly this many bytes, padded in the display's output names.
--- @param size number Wanted length.
--- @return string packet
function M.sized(size)
	return M.build({ outputs = "R" .. string.rep("R", size - #M.INITIAL + 4) })
end

return M
