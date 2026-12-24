--- tests/unit/layouts/adapters/input_source/test_input_source_group_worker.lua

--- ==============================================================================
--- MODULE: X11 Group Worker — what it asks the server and when it accepts
--- DESCRIPTION:
--- The child that puts an X11 session back on its first layout group after
--- setxkbmap: a switch is reported as done only when the server confirms the
--- first group, and every other outcome is a refusal that leaves no
--- connection open.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.x11_worker_fixture")

local FILE = "input_source_group_worker.lua"
local PARENT, SONAME = tostring(Fixture.PARENT), Fixture.SONAME
local LOCK, SYNC = "XkbLockGroup display 256 0", "XSync display 0"
local STATE, CLOSE = "XkbGetState display 256 out", "XCloseDisplay display"

--- A server that fills the reported state.
local function reports(group, locked, status)
	return function(_, _, state)
		state[0].group, state[0].locked_group = group, locked
		return status or 0
	end
end

--- Loads the worker over one case's answers.
local function load_worker(answers)
	answers.XkbLockGroup = answers.XkbLockGroup or function() return 1 end
	answers.XkbGetState = answers.XkbGetState or reports(0, 0)
	local double, trace = Fixture.native(answers)
	return (Fixture.start(FILE, double, nil)), trace, double
end

local function acceptance()
	helpers.it("accepts once the server reports its first group, active and locked", function()
		local worker, trace = load_worker({})
		helpers.assert_eq(worker.run({ PARENT, SONAME }), true)
		helpers.assert_eq(trace, Fixture.after_binding({ LOCK, SYNC, STATE, CLOSE }))
	end)

	helpers.it("refuses any other server answer and closes the connection once", function()
		local cases = {
			{ "the lock is refused", { XkbLockGroup = function() return 0 end }, { LOCK, CLOSE } },
			{ "the state is unreadable", { XkbGetState = reports(0, 0, 1) }, { LOCK, SYNC, STATE, CLOSE } },
			{ "another group is active", { XkbGetState = reports(1, 0) }, { LOCK, SYNC, STATE, CLOSE } },
			{ "another group is locked", { XkbGetState = reports(0, 1) }, { LOCK, SYNC, STATE, CLOSE } },
			{ "the library raises", { XSync = function() error("broken") end }, { LOCK, SYNC, CLOSE } },
		}
		for _, case in ipairs(cases) do
			local worker, trace = load_worker(case[2])
			helpers.assert_eq(worker.run({ PARENT, SONAME }), false, case[1])
			helpers.assert_eq(trace, Fixture.after_binding(case[3]), case[1])
		end
	end)
end

local function admission()
	helpers.it("refuses a malformed command line before touching the process", function()
		local cases = {
			{ "invalid parent", {} }, { "invalid parent", { "daemon", SONAME } },
			{ "invalid parent", { "0", SONAME } }, { "invalid parent", { "-1", SONAME } },
			{ "invalid parent", { "1.5", SONAME } }, { "invalid parent", { PARENT, SONAME, "extra" } },
			{ "invalid X11 soname", { PARENT } }, { "invalid X11 soname", { PARENT, "" } },
			{ "invalid X11 soname", { PARENT, 6 } },
			{ "invalid X11 soname", { PARENT, "../libX11.so" } }, { "invalid X11 soname", { PARENT, "libX11.so;" } },
		}
		for _, case in ipairs(cases) do
			local worker, trace = load_worker({})
			Fixture.assert_refused(case[1], worker.run, case[2])
			helpers.assert_eq(trace, {}, case[1])
		end
	end)

	helpers.it("serves a parent that runs as process 1", function()
		local worker = load_worker({ getppid = function() return 1 end })
		helpers.assert_eq(worker.run({ "1", SONAME }), true, "a container's first process is a valid parent")
	end)

	helpers.it("never opens the display when it cannot follow its parent", function()
		local worker, trace = load_worker({ prctl = function() return -1 end })
		Fixture.assert_refused("parent binding failed", worker.run, { PARENT, SONAME })
		helpers.assert_eq(trace, { Fixture.BINDING[1] })
		worker, trace = load_worker({ getppid = function() return 1 end })
		Fixture.assert_refused("parent already exited", worker.run, { PARENT, SONAME })
		helpers.assert_eq(trace, { Fixture.BINDING[1], Fixture.BINDING[2] })
	end)
end

local function command_line()
	helpers.it("exits 0 only when the first group is active", function()
		for _, path in ipairs({ "/driver/" .. FILE, "C:\\driver\\" .. FILE, FILE }) do
			local double = Fixture.native({ XkbLockGroup = function() return 1 end, XkbGetState = reports(0, 0) })
			local _, status = Fixture.start(FILE, double, { [0] = path, PARENT, SONAME })
			helpers.assert_eq(status, 0, path)
		end
		local refused = Fixture.native({ XkbLockGroup = function() return 0 end })
		local _, status = Fixture.start(FILE, refused, { [0] = "/driver/" .. FILE, PARENT, SONAME })
		helpers.assert_eq(status, 1, "a refused lock")
		_, status = Fixture.start(FILE, (Fixture.native({})), { [0] = "/driver/" .. FILE })
		helpers.assert_eq(status, 1, "a command line without a parent")
	end)

	helpers.it("does nothing when it is only required", function() Fixture.assert_inert(FILE) end)
end

helpers.describe("X11 group worker: acceptance", acceptance)
helpers.describe("X11 group worker: admission", admission)
helpers.describe("X11 group worker: command line", command_line)

return true
