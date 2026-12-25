--- tests/unit/platform/focus/windows/test_xcb_transport.lua

--- ==============================================================================
--- MODULE: libxcb Transport Tests
--- DESCRIPTION:
--- What the focus queries ask of libxcb and make of its replies, against a
--- scripted server: the connection, the screen of the display, each request,
--- and that every reply and error the library allocates is released once.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local XcbServer = require("tests.support.platform.focus_windows.xcb_server")

local ROOT, WINDOW = 71, 0x04400007

--- Binds a fresh module to a scripted server.
--- @param server table As XcbServer.new() takes it.
--- @return table focus, table transport, table server, table lines, boolean bound, string|nil reason
local function bind(server)
	if not server.box then XcbServer.new(server) end
	local logger, lines = Session.logger()
	local focus = Session.load("platform.focus.x11_focus", { ["core.logger.engine.shim"] = logger })
	local set, transport = focus._set_transport, nil
	focus._set_transport = function(built) transport = built; set(built) end
	local bound, reason = Session.with({ ffi = server.box.ffi }, focus.use_xcb)
	return focus, transport, server, lines, bound, reason
end

--- A transport connected to a scripted server.
--- @param server table
--- @return table transport, table server
local function connected(server)
	server.screens = server.screens or { ROOT }
	local _, transport = bind(server)
	helpers.assert_eq(transport.connect(), true, "the scripted server accepts")
	return transport, server
end

--- Disconnects, then checks that nothing leaked and nothing was released twice.
local function assert_balanced(transport, server, what)
	transport.disconnect()
	helpers.assert_eq(server.box.heap.balance(), {}, what .. ": every allocation is released exactly once")
end

helpers.describe("libxcb transport: binding the library", function()
	helpers.it("binds the installed library and says nothing", function()
		local focus, _, server, lines, bound, reason = bind({})
		helpers.assert_eq({ bound, reason }, { true })
		helpers.assert_eq(focus.has_transport(), true)
		helpers.assert_eq(server.box.loads, { "xcb", "xcb-randr" })
		helpers.assert_eq(lines, {}, "both libraries are there")
	end)

	helpers.it("falls back to the runtime file names where no development link exists", function()
		local server = XcbServer.new({ screens = { ROOT }, monitors = { { width = 5, height = 6 } }, monitors_of = ROOT })
		local libraries = server.libraries
		libraries["libxcb.so.1"], libraries.xcb = libraries.xcb, nil
		libraries["libxcb-randr.so.0"], libraries["xcb-randr"] = libraries["xcb-randr"], nil
		local transport = connected(server)
		helpers.assert_eq(transport.root(), ROOT)
		helpers.assert_eq(#transport.monitors(), 1)
	end)

	helpers.it("gives a reason, and binds nothing, on a machine without libxcb", function()
		local server = XcbServer.new({})
		server.libraries.xcb = nil
		local focus, _, _, _, bound, reason = bind(server)
		helpers.assert_eq(bound, false)
		helpers.assert_contains(reason, "not installed")
		helpers.assert_eq(focus.has_transport(), false)
	end)

	helpers.it("gives a reason on a runtime without the FFI", function()
		local preload = package.preload.ffi
		package.preload.ffi = function() error("no ffi here") end
		local bound, reason = Session.with({ ffi = false }, Session.load("platform.focus.x11_focus").use_xcb)
		package.preload.ffi = preload
		helpers.assert_eq(bound, false)
		helpers.assert_contains(reason, "FFI")
	end)
end)

helpers.describe("libxcb transport: declaring the library", function()
	helpers.it("binds again in a process that already declared the types", function()
		local server = XcbServer.new({ screens = { ROOT }, monitors = { { width = 5, height = 6 } }, monitors_of = ROOT })
		bind(server)
		local _, transport, _, lines, bound = bind(server)
		helpers.assert_eq(bound, true)
		helpers.assert_eq(lines, {}, "a second declaration is no failure of either library")
		transport.connect()
		helpers.assert_eq(#transport.monitors(), 1)
	end)

	helpers.it("takes a bare redefinition message for the same thing", function()
		local server = XcbServer.new({})
		bind(server)
		server.box.cdef_hook = function() error("redefinition", 0) end
		local _, _, _, lines, bound = bind(server)
		helpers.assert_eq(bound, true)
		helpers.assert_eq(lines, {})
	end)

	helpers.it("refuses declarations the runtime cannot read, with its words", function()
		local server = XcbServer.new({})
		server.box.cdef_hook = function() error("unexpected symbol", 0) end
		local focus, _, _, _, bound, reason = bind(server)
		helpers.assert_eq(bound, false)
		helpers.assert_contains(reason, "ffi.cdef failed")
		helpers.assert_contains(reason, "unexpected symbol")
		helpers.assert_eq(focus.has_transport(), false)
	end)
end)

helpers.describe("libxcb transport: the connection", function()
	helpers.it("answers nothing before it is connected", function()
		local _, transport, server = bind({ screens = { ROOT } })
		helpers.assert_eq(transport.healthy(), false)
		helpers.assert_eq(transport.root(), 0)
		transport.disconnect()
		helpers.assert_eq(server.box.heap.balance(), {}, "there is no connection to close")
		helpers.assert_eq(server.connects, 0)
	end)

	helpers.it("is healthy while the server is, and closes once", function()
		local transport, server = connected({})
		helpers.assert_eq(transport.root(), ROOT)
		helpers.assert_eq(transport.healthy(), true)
		server.broken = 1
		helpers.assert_eq(transport.healthy(), false, "libxcb reports the broken connection")
		server.broken = nil
		transport.disconnect()
		helpers.assert_eq({ transport.healthy(), transport.root() }, { false, 0 })
		assert_balanced(transport, server, "closing twice")
	end)

	helpers.it("reports a refused connection and releases it", function()
		for name, server in pairs({ broken = { broken = 1 }, null = { connect_null = true } }) do
			local _, transport = bind(server)
			local ok, reason = transport.connect()
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(reason, "cannot connect to the X server", name)
			helpers.assert_eq(transport.healthy(), false, name)
			helpers.assert_eq(server.box.heap.balance(), {}, name .. ": the refused connection is released")
		end
	end)

	helpers.it("reports a server without a screen and releases the connection", function()
		local _, transport, server = bind({ screens = {} })
		local ok, reason = transport.connect()
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "no screen")
		helpers.assert_eq(server.box.heap.balance(), {})
	end)

	helpers.it("uses the root of the screen DISPLAY names", function()
		for screen, root in pairs({ [0] = 21, [1] = 22, [2] = 23, [7] = 23 }) do
			local transport = connected({ screens = { 21, 22, 23 }, default_screen = screen })
			helpers.assert_eq(transport.root(), root, "screen " .. screen)
		end
	end)
end)

helpers.describe("libxcb transport: atoms, selections and the pointer", function()
	helpers.it("interns a name, known to the server or not yet", function()
		local transport, server = connected({ atoms = { _NET_WM_PID = 412 } })
		helpers.assert_eq(transport.intern("_NET_WM_PID"), 412)
		helpers.assert_true(transport.intern("_NEVER_SEEN") > 0, "the server makes the atom")
		server.failing.intern = true
		helpers.assert_nil(transport.intern("_NET_WM_PID"))
		server.failing.intern = "silent"
		helpers.assert_nil(transport.intern("_NET_WM_PID"))
		assert_balanced(transport, server, "atoms")
	end)

	helpers.it("names the window that owns a selection, 0 for none", function()
		local transport, server = connected({ owners = { [1] = WINDOW } })
		helpers.assert_eq(transport.selection_owner(1), WINDOW)
		helpers.assert_eq(transport.selection_owner(2), 0)
		server.failing.owner = true
		helpers.assert_nil(transport.selection_owner(1))
		server.failing.owner = "silent"
		helpers.assert_nil(transport.selection_owner(1))
		assert_balanced(transport, server, "selection owners")
	end)

	helpers.it("reads the client id mask of the connection setup", function()
		helpers.assert_eq((connected({ client_mask = 0x3fffff })).client_window_mask(), 0x3fffff)
	end)

	helpers.it("reads the cursor on the root window, and only there", function()
		local transport, server = connected({ pointer = { x = -30, y = 640, root = ROOT } })
		helpers.assert_eq({ transport.pointer() }, { -30, 640 })
		server.pointer.root = ROOT + 1
		helpers.assert_eq(select("#", transport.pointer()), 1, "a cursor on another screen has no position here")
		helpers.assert_nil((transport.pointer()))
		server.failing.pointer = true
		helpers.assert_nil((transport.pointer()))
		server.failing.pointer = "silent"
		helpers.assert_nil((transport.pointer()))
		assert_balanced(transport, server, "the pointer")
	end)
end)

helpers.describe("libxcb transport: windows", function()
	helpers.it("places a window in root coordinates, not in its frame's", function()
		local transport, server = connected({ frames = {
			[ROOT] = { x = 0, y = 0, w = 1920, h = 1080 }, [WINDOW] = { x = -12, y = 340, w = 800, h = 600 } } })
		helpers.assert_eq({ transport.geometry(WINDOW) }, { -12, 340, 800, 600 })
		for _, request in ipairs({ "geometry", "translate" }) do
			for _, how in ipairs({ true, "silent" }) do
				server.failing = { [request] = how }
				helpers.assert_eq({ transport.geometry(WINDOW) }, {}, "a window that is gone: " .. request)
			end
		end
		assert_balanced(transport, server, "geometry")
	end)

	helpers.it("reads a property with its type and format, and leaves it in place", function()
		local held = { type = 31, format = 8, bytes = "one title\0that goes on" }
		local transport, server = connected({ properties = { [WINDOW] = { [39] = held, [40] = { type = 6, format = 32, bytes = "" },
			[41] = { type = 31, format = 8, bytes = "x" } } } })
		for _ = 1, 2 do helpers.assert_eq(transport.property(WINDOW, 39, 0, 100), held, "any type is accepted") end
		helpers.assert_eq(transport.property(WINDOW, 39, 31, 2).bytes, "one titl", "the length counts 32-bit units")
		helpers.assert_eq(transport.property(WINDOW, 39, 33, 100), { type = 31, format = 8, bytes = "" }, "another type")
		helpers.assert_eq(transport.property(WINDOW, 40, 6, 1), { type = 6, format = 32, bytes = "" }, "an empty value")
		helpers.assert_eq(transport.property(WINDOW, 41, 31, 1).bytes, "x", "one byte")
		helpers.assert_nil(transport.property(WINDOW, 99, 0, 1), "a property the window does not have")
		server.failing.property = true
		helpers.assert_nil(transport.property(WINDOW, 39, 0, 1), "a window that is gone")
		server.failing.property = "silent"
		helpers.assert_nil(transport.property(WINDOW, 39, 0, 1), "a connection that is gone")
		assert_balanced(transport, server, "properties")
	end)
end)
