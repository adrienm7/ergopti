--- tests/unit/platform/focus/windows/test_x11_connection.lua

--- ==============================================================================
--- MODULE: X11 Focus Connection Tests
--- DESCRIPTION:
--- One connection to the X server, opened by the first question, reopened after
--- a failure no more than once per delay, and a reason for every question no
--- server answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")
local X11 = require("tests.support.platform.focus_windows.x11_transport")

local TAG = "platform.focus.x11_focus"
local WINDOW = 500

--- A window every question can be asked about.
--- @return table script
local function desktop()
	return {
		windows = {
			[X11.ROOT] = { _NET_ACTIVE_WINDOW = X11.numbers("WINDOW", WINDOW), _NET_CURRENT_DESKTOP = X11.numbers("CARDINAL", 2),
				_NET_CLIENT_LIST = X11.numbers("WINDOW", WINDOW) },
			[WINDOW] = { _NET_WM_NAME = X11.text("UTF8_STRING", "Notes"), WM_CLASS = X11.text("STRING", "notes\0Notes\0") },
		},
		geometry = { [X11.ROOT] = { 0, 0, 1920, 1080 }, [WINDOW] = { 10, 20, 300, 200 } },
		pointer = { 4, 5 }, owner = WINDOW, mask = 0xff,
	}
end

--- Loads a module over a clock the case moves.
--- @param script table|nil Script of the transport; nil binds none.
--- @return table focus, table clock { now }, table lines
local function open(script)
	local clock = { now = 50000 }
	local logger, lines = Session.logger()
	local focus = Session.load(TAG, { ["core.logger.engine.shim"] = logger,
		["core.logger.engine.monotonic"] = { now_ms = function() return clock.now end } })
	if script then focus._set_transport(X11.new(script)) end
	return focus, clock, lines
end

-- Every question, with the position of its reason among what it returns.
local QUESTIONS = {
	query = 4, current_desktop = 2, pointer_position = 2, active_topology = 2, screen_frame = 2, active_frame = 2, clients = 2,
}

--- Asks one question and returns its first value and its reason.
local function ask(focus, name)
	local answers = { focus[name]() }
	return answers[1], answers[QUESTIONS[name]]
end

helpers.describe("X11 connection: a server that cannot be reached", function()
	helpers.it("gives the reason to every question", function()
		for name in pairs(QUESTIONS) do
			local value, reason = ask(open(nil), name)
			helpers.assert_nil(value, name)
			helpers.assert_eq(reason, "no X transport", name)

			local script = desktop()
			script.refuse = true
			value, reason = ask(open(script), name)
			helpers.assert_nil(value, name)
			helpers.assert_eq(reason, "no server", name)

			script.refuse, script.silent = nil, true
			value, reason = ask(open(script), name)
			helpers.assert_nil(value, name)
			helpers.assert_eq(reason, "connect refused", name .. ": a transport without words still gets a reason")
		end
	end)

	helpers.it("names no class and no selection owner", function()
		local script = desktop()
		script.refuse = true
		for _, focus in ipairs({ (open(nil)), (open(script)) }) do
			helpers.assert_nil(focus.window_class(WINDOW))
			helpers.assert_eq(focus.active_window_owns_primary(), false)
		end
	end)

	helpers.it("tries again after two seconds, not before", function()
		local script = desktop()
		script.refuse = true
		local focus, clock = open(script)
		focus.query()
		script.refuse = nil
		clock.now = 51999
		local value, reason = ask(focus, "query")
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "connection retry pending")
		helpers.assert_eq(script.connects, 1, "one attempt within the delay")
		clock.now = 52000
		helpers.assert_eq((focus.query()), tostring(WINDOW))
		helpers.assert_eq(script.connects, 2)
	end)
end)

helpers.describe("X11 connection: its life", function()
	helpers.it("opens once, on the first question, and says so", function()
		local script = desktop()
		local focus, _, lines = open(script)
		helpers.assert_eq(script.connects, 0, "binding asks nothing")
		for _ = 1, 3 do helpers.assert_eq((focus.query()), tostring(WINDOW)) end
		helpers.assert_eq(script.connects, 1)
		helpers.assert_eq(Session.written(lines), { "success " .. TAG })
	end)

	helpers.it("closes a broken connection, warns, and forgets its atoms", function()
		local script = desktop()
		local focus, clock, lines = open(script)
		focus.query()
		script.broken, clock.now = true, clock.now + 1
		local value, reason = ask(focus, "query")
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "connection retry pending")
		helpers.assert_eq({ script.connects, script.disconnects }, { 1, 1 })
		helpers.assert_eq(Session.written(lines), { "success " .. TAG, "warn " .. TAG })
		focus.query()
		helpers.assert_eq(script.disconnects, 1, "a closed connection is not closed again")
		script.broken, clock.now = nil, clock.now + 2000
		helpers.assert_eq((focus.query()), tostring(WINDOW))
		helpers.assert_eq(script.interned._NET_ACTIVE_WINDOW, 2, "atoms belong to one server")
	end)

	helpers.it("survives a transport that fails while it closes", function()
		local script = desktop()
		local transport = X11.new(script)
		transport.disconnect = function() error("already gone") end
		local focus, clock = open(nil)
		focus._set_transport(transport)
		focus.query()
		script.broken = true
		helpers.assert_nil((focus.query()))
		script.broken, clock.now = nil, clock.now + 2000
		focus.query()
		focus.close()
		focus.query()
		focus._set_transport(nil)
		helpers.assert_eq(focus.has_transport(), false)
	end)
end)

helpers.describe("X11 connection: closing it", function()
	helpers.it("closes an open connection once and reconnects for the next question", function()
		local script = desktop()
		local focus, clock, lines = open(script)
		focus.close()
		helpers.assert_eq({ script.disconnects, #lines }, { 0, 0 }, "nothing is open yet")
		focus.query()
		focus.close()
		focus.close()
		helpers.assert_eq(script.disconnects, 1)
		helpers.assert_eq(Session.written(lines), { "success " .. TAG, "info " .. TAG })
		clock.now = clock.now + 2000
		focus.query()
		helpers.assert_eq(script.connects, 2)
		helpers.assert_eq(script.interned._NET_ACTIVE_WINDOW, 2, "atoms belong to one connection")
	end)

	helpers.it("closes nothing when no transport is bound", function()
		local focus, _, lines = open(nil)
		focus.close()
		helpers.assert_eq(lines, {})
	end)

	helpers.it("releases the former transport and starts afresh with a new one", function()
		local former, refused = desktop(), desktop()
		refused.refuse = true
		local focus = open(former)
		focus._set_transport(X11.new(former))
		helpers.assert_eq(former.disconnects, 0, "it was never connected")
		focus.query()
		focus._set_transport(X11.new(refused))
		helpers.assert_eq(refused.disconnects, 0)
		focus.query()
		local fresh = desktop()
		focus._set_transport(X11.new(fresh))
		helpers.assert_eq(refused.disconnects, 0, "a refused connection is not open")
		helpers.assert_eq((focus.query()), tostring(WINDOW), "the former failure does not delay the new server")
		helpers.assert_eq(fresh.interned._NET_ACTIVE_WINDOW, 1, "the atoms are asked of the new server")
	end)

	helpers.it("releases an open transport it replaces", function()
		local script = desktop()
		local first = X11.new(script)
		local closed = 0
		first.disconnect = function() closed = closed + 1 end
		local focus = open(nil)
		focus._set_transport(first)
		focus.query()
		focus._set_transport(nil)
		helpers.assert_eq(closed, 1)
		helpers.assert_eq(focus.has_transport(), false)
	end)
end)

helpers.describe("X11 connection: atoms", function()
	helpers.it("asks each name once per connection", function()
		local script = desktop()
		local focus = open(script)
		for _ = 1, 3 do focus.query() end
		helpers.assert_eq(script.interned, { _NET_ACTIVE_WINDOW = 1, _NET_WM_NAME = 1, UTF8_STRING = 1, _NET_WM_PID = 1 })
	end)

	helpers.it("asks again for a name the server could not give", function()
		local script = desktop()
		script.missing = { _NET_ACTIVE_WINDOW = false }
		local focus = open(script)
		helpers.assert_nil((focus.query()), "without the property's name there is no active window")
		script.missing = { _NET_ACTIVE_WINDOW = 0 }
		helpers.assert_nil((focus.query()), "0 names no atom")
		script.missing = nil
		helpers.assert_eq((focus.query()), tostring(WINDOW))
		helpers.assert_eq(script.interned._NET_ACTIVE_WINDOW, 3)
	end)
end)
