--- tests/unit/platform/focus/windows/test_xcb_monitors.lua

--- ==============================================================================
--- MODULE: RandR Monitor List Tests
--- DESCRIPTION:
--- The monitors read through libxcb-randr: announced version, bounds, the
--- longest list, and every machine that has no such list, where the window
--- queries keep working without it.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local XcbServer = require("tests.support.platform.focus_windows.xcb_server")

local ROOT = 88

--- Connects a fresh transport to a scripted server.
--- @param server table As XcbServer.new() takes it.
--- @return table transport, table server, table lines Log lines.
local function connect(server)
	server.screens, server.monitors_of = { ROOT }, ROOT
	server = server.box and server or XcbServer.new(server)
	local logger, lines = Session.logger()
	local focus, transport = Session.load("platform.focus.x11_focus", { ["core.logger.engine.shim"] = logger }), nil
	focus._set_transport = function(built) transport = built end
	helpers.assert_eq(Session.with({ ffi = server.box.ffi }, focus.use_xcb), true, "the window queries do not need RandR")
	helpers.assert_eq(transport.connect(), true)
	return transport, server, lines
end

--- Closes the connection and checks the allocations.
local function assert_balanced(transport, server)
	transport.disconnect()
	helpers.assert_eq(server.box.heap.balance(), {}, "every allocation is released exactly once")
end

--- A list of side-by-side monitors.
local function row(count)
	local out = {}
	for index = 1, count do out[index] = { x = (index - 1) * 100, y = -index, width = 100, height = 50 + index } end
	return out
end

helpers.describe("RandR monitors: a server that lists them", function()
	helpers.it("announces version 1.5 and reads each monitor's bounds", function()
		local transport, server, lines = connect({ monitors = {
			{ x = -1920, y = 0, width = 1920, height = 1080 }, { x = 0, y = -200, width = 2560, height = 1440 } } })
		helpers.assert_eq(transport.monitors(), {
			{ x = -1920, y = 0, width = 1920, height = 1080 }, { x = 0, y = -200, width = 2560, height = 1440 } })
		helpers.assert_eq(server.announced, { 1, 5 }, "the version whose monitor request is used")
		helpers.assert_eq(lines, {})
		assert_balanced(transport, server)
	end)

	helpers.it("answers an empty list for a server without a monitor", function()
		local transport, server = connect({})
		helpers.assert_eq(transport.monitors(), {})
		assert_balanced(transport, server)
	end)

	helpers.it("reads at most sixteen monitors", function()
		local transport = connect({ monitors = row(17) })
		helpers.assert_eq(transport.monitors(), row(16))
	end)

	helpers.it("answers nothing for a refused or lost request", function()
		for _, how in ipairs({ true, "silent" }) do
			local transport, server = connect({ monitors = row(1), failing = { monitors = how } })
			helpers.assert_nil(transport.monitors())
			assert_balanced(transport, server)
		end
	end)
end)

helpers.describe("RandR monitors: a machine without the list", function()
	helpers.it("needs version 1.5 of the extension, or a later one", function()
		local cases = { { 1, 4, false }, { 1, 5, true }, { 1, 6, true }, { 2, 0, true }, { 0, 9, false } }
		for _, case in ipairs(cases) do
			local transport, server = connect({ randr = { case[1], case[2] }, monitors = row(1) })
			helpers.assert_eq(transport.monitors() ~= nil, case[3], "RandR " .. case[1] .. "." .. case[2])
			assert_balanced(transport, server)
		end
	end)

	helpers.it("answers nothing when the version request fails", function()
		for _, how in ipairs({ true, "silent" }) do
			local transport, server = connect({ monitors = row(1), failing = { ["randr version"] = how } })
			helpers.assert_nil(transport.monitors())
			assert_balanced(transport, server)
		end
	end)

	helpers.it("answers nothing for a library too old for the version request", function()
		local server = XcbServer.new({ monitors = row(1) })
		server.libraries["xcb-randr"].xcb_randr_query_version = nil
		helpers.assert_nil((connect(server)).monitors())
	end)

	helpers.it("forgets the list of the server it left", function()
		local transport, server = connect({ monitors = row(1) })
		helpers.assert_eq(#transport.monitors(), 1)
		transport.disconnect()
		server.randr = { 1, 2 }
		transport.connect()
		helpers.assert_nil(transport.monitors(), "the new server lists none")
	end)

	helpers.it("says at INFO that libxcb-randr is missing or unreadable", function()
		local missing = XcbServer.new({ monitors = row(1) })
		missing.libraries["xcb-randr"] = nil
		local unreadable = XcbServer.new({ monitors = row(1) })
		unreadable.box.cdef_hook = function(text)
			if text:find("randr", 1, true) then error("unexpected symbol", 0) end
		end
		for name, server in pairs({ missing = missing, unreadable = unreadable }) do
			local transport, _, lines = connect(server)
			helpers.assert_nil(transport.monitors(), name)
			helpers.assert_eq(transport.root(), ROOT, name)
			helpers.assert_eq(Session.written(lines), { "info platform.focus.x11_focus" }, name)
		end
	end)
end)
