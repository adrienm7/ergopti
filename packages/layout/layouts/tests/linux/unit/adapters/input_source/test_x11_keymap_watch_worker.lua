--- tests/unit/layouts/adapters/input_source/test_x11_keymap_watch_worker.lua

--- ==============================================================================
--- MODULE: X11 Keymap Watch Worker — what it reports and when it stops
--- DESCRIPTION:
--- The child that tells the daemon the X server got a new keymap: one line per
--- keymap event, nothing for the other events, and an end the daemon can tell
--- from its own exit.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.x11_worker_fixture")

local FILE = "x11_keymap_watch_worker.lua"
local PARENT, SONAME = Fixture.PARENT, Fixture.SONAME
local XKB_EVENT = 85
local QUERY, SELECT = "XkbQueryExtension display out out out out out", "XkbSelectEvents display 256 3 3"
local SYNC, NEXT, CLOSE = "XSync display 0", "XNextEvent display out", "XCloseDisplay display"

--- A server that delivers one event per entry; the parent is gone at "exit".
--- @param events table Event types, or "exit".
--- @param answers table|nil More native answers.
--- @return table double, table trace, table version The version asked for.
local function server(events, answers)
	answers = answers or {}
	local parent, position, version = PARENT, 0, {}
	answers.getppid = answers.getppid or function() return parent end
	answers.XkbQueryExtension = answers.XkbQueryExtension or function(_, _, base, _, major, minor)
		base[0] = XKB_EVENT
		version[1], version[2] = major[0], minor[0]
		return 1
	end
	answers.XkbSelectEvents = answers.XkbSelectEvents or function() return 1 end
	answers.XNextEvent = function(_, event)
		position = position + 1
		-- libX11 leaves the process when the connection is lost.
		if events[position] == nil then error("connection lost", 0) end
		if events[position] == "exit" then parent = 1 end
		event.type = events[position] == "exit" and XKB_EVENT or events[position]
		return 0
	end
	local double, trace = Fixture.native(answers)
	return double, trace, version
end

--- An emit that records its lines and fails on one of them.
local function recorder(lines, failing)
	return function(line)
		lines[#lines + 1] = line
		return line ~= failing
	end
end

local function listening()
	helpers.it("reports each keymap event, and nothing else, until its parent exits", function()
		local double, trace, version = server({ XKB_EVENT, 84, 86, XKB_EVENT, "exit" })
		local worker, lines = Fixture.start(FILE, double, nil), {}
		local reason, parent_gone = worker.run(SONAME, PARENT, recorder(lines))
		helpers.assert_eq(lines, { "ready", "keymap", "keymap" })
		helpers.assert_eq(reason, "parent exited")
		helpers.assert_eq(parent_gone, true)
		helpers.assert_eq(version, { 1, 0 }, "XKB 1.0 is the version libX11 speaks")
		local expected = { QUERY, SELECT, SYNC }
		for _ = 1, 5 do
			expected[#expected + 1] = NEXT
			expected[#expected + 1] = "C.getppid"
		end
		expected[#expected + 1] = CLOSE
		helpers.assert_eq(trace, Fixture.after_binding(expected))
	end)

	helpers.it("stops with its connection closed when the daemon no longer reads it", function()
		for failing, calls in pairs({
			ready = { QUERY, SELECT, SYNC, CLOSE },
			keymap = { QUERY, SELECT, SYNC, NEXT, "C.getppid", CLOSE },
		}) do
			local double, trace = server({ XKB_EVENT })
			local worker = Fixture.start(FILE, double, nil)
			local reason, parent_gone = worker.run(SONAME, PARENT, recorder({}, failing))
			helpers.assert_eq(reason, "stdout closed", failing)
			helpers.assert_eq(parent_gone, false, failing)
			helpers.assert_eq(trace, Fixture.after_binding(calls), failing)
		end
	end)
end

local function admission()
	helpers.it("refuses a malformed request before touching the process", function()
		for _, case in ipairs({
			{ "invalid X11 soname", nil, PARENT }, { "invalid X11 soname", 6, PARENT },
			{ "invalid X11 soname", "../libX11.so", PARENT }, { "invalid X11 soname", "", PARENT },
			{ "invalid parent", SONAME, nil }, { "invalid parent", SONAME, 0 },
			{ "invalid parent", SONAME, -1 }, { "invalid parent", SONAME, 1.5 },
		}) do
			local double, trace = server({ "exit" })
			local worker = Fixture.start(FILE, double, nil)
			Fixture.assert_refused(case[1], worker.run, case[2], case[3], recorder({}))
			helpers.assert_eq(trace, {}, case[1])
		end
	end)

	helpers.it("serves a parent that runs as process 1", function()
		local double = server({}, { getppid = function() return 1 end })
		local worker, lines = Fixture.start(FILE, double, nil), {}
		worker.run(SONAME, 1, recorder(lines, "ready"))
		helpers.assert_eq(lines, { "ready" }, "a container's first process is a valid parent")
	end)

	helpers.it("never says ready when it cannot listen", function()
		local zero = function() return 0 end
		for _, case in ipairs({
			{ "parent binding failed", { prctl = function() return -1 end }, 1 },
			{ "parent already exited", { getppid = function() return 1 end }, 2 },
			{ "X display unavailable", { XOpenDisplay = function() return Fixture.NULL end }, 4 },
			{ "XKB extension unavailable", { XkbQueryExtension = zero }, 5 },
			{ "XKB event selection refused", { XkbSelectEvents = zero }, 6 },
		}) do
			local double, trace = server({}, case[2])
			local worker, lines = Fixture.start(FILE, double, nil), {}
			Fixture.assert_refused(case[1], worker.run, SONAME, PARENT, recorder(lines))
			helpers.assert_eq(lines, {}, case[1])
			helpers.assert_eq(#trace, case[3], case[1] .. " ends the start-up there")
		end
	end)
end

--- Runs the worker as a command over doubled standard streams.
--- @param double table Native double.
--- @param stream table|nil { write, flush } results; healthy when nil.
--- @return integer status, string out, string err, integer flushes
local function run_command(double, stream)
	local out, err, flushes = {}, {}, 0
	local old_out, old_err = io.stdout, io.stderr
	local file = {
		write = function(self, ...)
			if stream and stream.write == false then return nil, "Broken pipe" end
			out[#out + 1] = table.concat({ ... })
			return self
		end,
		flush = function(self)
			flushes = flushes + 1
			if stream and stream.flush == false then return nil, "Broken pipe" end
			return self
		end,
	}
	io.stdout = file
	io.stderr = { write = function(self, ...) err[#err + 1] = table.concat({ ... }); return self end }
	local ok, module, status = pcall(Fixture.start, FILE, double,
		{ [0] = "/driver/" .. FILE, SONAME, tostring(PARENT) })
	io.stdout, io.stderr = old_out, old_err
	if not ok then error(module, 0) end
	return status, table.concat(out), table.concat(err), flushes
end

local function command_line()
	helpers.it("prints flushed lines and exits 0 when its parent is gone", function()
		local status, out, err, flushes = run_command((server({ XKB_EVENT, "exit" })))
		helpers.assert_eq(status, 0)
		helpers.assert_eq(out, "ready\nkeymap\n")
		helpers.assert_eq(flushes, 2, "a buffered line would reach the daemon late")
		helpers.assert_contains(err, "keymap watch worker stopped: parent exited\n")
	end)

	helpers.it("exits 1 for every other end and says why", function()
		for _, case in ipairs({
			{ "stdout closed", server({}), { write = false } },
			{ "stdout closed", server({}), { flush = false } },
			{ "connection lost", server({}) },
			{ "XKB extension unavailable", server({}, { XkbQueryExtension = function() return 0 end }) },
		}) do
			local status, _, err = run_command(case[2], case[3])
			helpers.assert_eq(status, 1, case[1])
			helpers.assert_contains(err, case[1])
		end
	end)

	helpers.it("exits 1 when it is started without its arguments", function()
		local old_err = io.stderr
		io.stderr = { write = function(self) return self end }
		local ok, module, status = pcall(Fixture.start, FILE, (server({})), { [0] = "/driver/" .. FILE })
		io.stderr = old_err
		helpers.assert_true(ok, tostring(module))
		helpers.assert_eq(status, 1)
	end)

	helpers.it("does nothing when it is only required", function() Fixture.assert_inert(FILE) end)
end

helpers.describe("X11 keymap watch worker: listening", listening)
helpers.describe("X11 keymap watch worker: admission", admission)
helpers.describe("X11 keymap watch worker: command line", command_line)

return true
