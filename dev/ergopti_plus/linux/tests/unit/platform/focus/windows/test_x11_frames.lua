--- tests/unit/platform/focus/windows/test_x11_frames.lua

--- ==============================================================================
--- MODULE: X11 Frames and Topology Tests
--- DESCRIPTION:
--- Where the focused window is: its frame and the screen's, its state in the
--- window manager's words, and the monitor that holds its centre.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local X11 = require("tests.support.platform.focus_windows.x11_transport")

local WINDOW = 600

--- Loads a module over a desktop whose active window has this geometry.
--- @param frame table|nil { x, y, w, h }
--- @param script table|nil More of the transport's script.
--- @param held table|nil Properties of the window.
--- @return table focus
local function open(frame, script, held)
	script = script or {}
	script.windows = { [X11.ROOT] = { _NET_ACTIVE_WINDOW = X11.numbers("WINDOW", WINDOW) }, [WINDOW] = held or {} }
	script.geometry = script.geometry or {}
	script.geometry[WINDOW] = frame
	local focus = Session.load("platform.focus.x11_focus")
	focus._set_transport(X11.new(script))
	return focus
end

-- What a server cannot mean by a frame: a missing side, or no surface.
local NO_FRAME = {
	["no answer"] = false, ["no x"] = { nil, 2, 30, 40 }, ["no height"] = { 1, 2, 30, nil }, ["no width"] = { 1, 2, 0, 40 },
	["flat"] = { 1, 2, 30, 0 }, ["negative width"] = { 1, 2, -5, 40 }, ["negative height"] = { 1, 2, 30, -5 },
}

helpers.describe("X11 frames: the window and the screen", function()
	helpers.it("reads both, down to one pixel", function()
		local focus = open({ -7, 0, 1, 1 }, { geometry = { [X11.ROOT] = { 0, 0, 1, 1 } } })
		helpers.assert_eq({ focus.active_frame() }, { { x = -7, y = 0, w = 1, h = 1 } })
		helpers.assert_eq({ focus.screen_frame() }, { { x = 0, y = 0, w = 1, h = 1 } })
	end)

	helpers.it("answers nothing for a frame that cannot be drawn on", function()
		for name, frame in pairs(NO_FRAME) do
			helpers.assert_eq({ open(frame or nil).active_frame() }, {}, name)
			helpers.assert_eq({ open(nil, { geometry = { [X11.ROOT] = frame or nil } }).screen_frame() }, {}, name)
			local topology, reason = open(frame or nil).active_topology()
			helpers.assert_nil(topology, name)
			helpers.assert_contains(reason, "no geometry", name)
		end
	end)

	helpers.it("says when the transport cannot read geometry", function()
		local transport = X11.new({})
		transport.geometry = nil
		local focus = open({ 1, 2, 3, 4 })
		focus._set_transport(transport)
		local topology, reason = focus.active_topology()
		helpers.assert_nil(topology)
		helpers.assert_contains(reason, "cannot read window geometry")
	end)
end)

helpers.describe("X11 frames: the window's state", function()
	--- The state of a window whose _NET_WM_STATE is this property.
	local function state_of(property, missing)
		return open({ 0, 0, 1, 1 }, { missing = missing }, { _NET_WM_STATE = property }).active_topology().state
	end

	--- The state property naming these atoms.
	local function naming(...)
		local values = {}
		for index, name in ipairs({ ... }) do values[index] = X11.ATOMS["_NET_WM_STATE_" .. name] or tonumber(name) end
		return X11.numbers("ATOM", (table.unpack or unpack)(values))
	end

	helpers.it("needs both axes, or fullscreen, to be maximized", function()
		helpers.assert_eq(state_of(naming("MAXIMIZED_VERT")), "normal")
		helpers.assert_eq(state_of(naming("MAXIMIZED_HORZ")), "normal")
		helpers.assert_eq(state_of(naming("MAXIMIZED_HORZ", "MAXIMIZED_VERT")), "maximized")
		helpers.assert_eq(state_of(naming("FULLSCREEN")), "maximized")
		helpers.assert_eq(state_of(naming("MAXIMIZED_HORZ", "MAXIMIZED_VERT", "HIDDEN")), "minimized", "hidden wins")
	end)

	helpers.it("is normal without a readable state", function()
		helpers.assert_eq(state_of(nil), "normal")
		helpers.assert_eq(state_of(naming("9999")), "normal")
		helpers.assert_eq(state_of({ type = X11.ATOMS.ATOM, format = 8, bytes = X11.longs(X11.ATOMS._NET_WM_STATE_HIDDEN) }), "normal")
		helpers.assert_eq(state_of(naming("HIDDEN"), { _NET_WM_STATE = false }), "normal", "no such atom")
		helpers.assert_eq(state_of(naming("HIDDEN"), { _NET_WM_STATE_HIDDEN = false }), "normal", "no such state")
		local cut = { type = X11.ATOMS.ATOM, format = 32, bytes = X11.longs(9999, X11.ATOMS._NET_WM_STATE_HIDDEN):sub(1, 6) }
		helpers.assert_eq(state_of(cut), "normal", "a cut entry names nothing")
	end)

	helpers.it("reads the first thirty-two states", function()
		local values = {}
		for index = 1, 31 do values[index] = "9999" end
		values[32] = "HIDDEN"
		helpers.assert_eq(state_of(naming((table.unpack or unpack)(values))), "minimized")
		values[32], values[33] = "9999", "HIDDEN"
		helpers.assert_eq(state_of(naming((table.unpack or unpack)(values))), "normal")
	end)
end)

helpers.describe("X11 frames: the monitor", function()
	local MONITORS = {
		{ x = 0, y = 100, width = 1000, height = 500 }, { x = 1000, y = 100, width = 800, height = 600 },
	}

	--- The monitor of a one-pixel window at a point, so that the point is its centre.
	local function at(x, y, monitors)
		return open({ x, y, 1, 1 }, { monitors = monitors or MONITORS }).active_topology().monitor
	end

	helpers.it("is named by its bounds, with its width", function()
		local first, second = { id = "0,100,1000,600", width = 1000 }, { id = "1000,100,1800,700", width = 800 }
		helpers.assert_eq(at(0, 100), first, "its first pixel")
		helpers.assert_eq(at(999, 599), first, "its last pixel")
		helpers.assert_eq(at(1000, 100), second)
		helpers.assert_eq(at(1799, 699), second)
	end)

	helpers.it("is unknown outside every monitor or without a list", function()
		for _, point in ipairs({ { -1, 300 }, { 500, 99 }, { 500, 600 }, { 1800, 300 }, { 1200, 700 } }) do
			helpers.assert_nil(at(point[1], point[2]), point[1] .. "," .. point[2])
		end
		helpers.assert_nil(at(5, 200, "none"), "a transport that lists none")
		local focus = open({ 5, 200, 1, 1 })
		local transport = X11.new({ geometry = { [WINDOW] = { 5, 200, 1, 1 } },
			windows = { [X11.ROOT] = { _NET_ACTIVE_WINDOW = X11.numbers("WINDOW", WINDOW) } } })
		transport.monitors = nil
		focus._set_transport(transport)
		helpers.assert_eq(focus.active_topology(), { window = WINDOW, x = 5, y = 200, w = 1, h = 1, state = "normal" })
	end)

	helpers.it("holds the centre of the window, not its corner", function()
		helpers.assert_eq(open({ 900, 0, 201, 201 }, { monitors = MONITORS }).active_topology().monitor.width, 800)
		helpers.assert_eq(open({ 900, 0, 199, 201 }, { monitors = MONITORS }).active_topology().monitor.width, 1000)
		helpers.assert_nil(open({ 900, 0, 201, 199 }, { monitors = MONITORS }).active_topology().monitor)
	end)
end)
