--- tests/unit/clipboard/adapters/test_selection_watch_worker.lua

--- ==============================================================================
--- MODULE: X11 Clipboard Watch Worker Tests (Linux)
--- DESCRIPTION:
--- The process that listens to the X server, over a stand-in server: what it asks
--- for, what it prints at each change, and why it ends. It must end with the
--- driver, and never reads a content.
--- ==============================================================================

local helpers = require("tests.helpers")
local Worker = require("clipboard.adapters.x11_selection_watch_worker")

local PARENT, FIRST_EVENT, WINDOW, CLIPBOARD = 4242, 87, 5, 9
local OTHER_EVENT = 12
local X11, XFIXES = "libX11.so.6", "libXfixes.so.3"

--- Runs a body over a server that answers these events.
--- @param world table { events, parent?, bound?, display?, extension?, most? = lines the reader takes }
--- @return boolean ok, string reason
local function over_server(world, body)
	world.lines, world.asked, world.closed = {}, {}, 0
	local libraries = {
		[X11] = {
			XOpenDisplay = function() return world.display ~= false and "display" or nil end,
			XDefaultRootWindow = function() return WINDOW end,
			XInternAtom = function(_, name) helpers.assert_eq(name, "CLIPBOARD"); return CLIPBOARD end,
			XSync = function() world.synced = true end,
			XNextEvent = function(_, event) event.type = assert(table.remove(world.events, 1), "the worker went on for ever") end,
			XCloseDisplay = function() world.closed = world.closed + 1 end,
		},
		[XFIXES] = {
			XFixesQueryExtension = function(_, base) base[0] = FIRST_EVENT; return world.extension == false and 0 or 1 end,
			XFixesSelectSelectionInput = function(_, window, atom, mask) world.asked = { window, atom, mask } end,
		},
	}
	local held = package.loaded.ffi
	package.loaded.ffi = {
		cdef = function() end, cast = function(_, value) return value end, new = function() return {} end,
		load = function(name) return assert(libraries[name], name) end,
		C = { prctl = function(option, signal) world.bound_to = { option, signal }; return world.bound == false and -1 or 0 end,
			getppid = function() return world.parent or PARENT end },
	}
	local ok, reason = pcall(body, function(line)
		world.lines[#world.lines + 1] = line
		return #world.lines < (world.most or math.huge)
	end)
	package.loaded.ffi = held
	return ok, reason
end

--- Runs the worker over a server, in this process.
local function listen(world)
	return over_server(world, function(emit) return Worker.run(X11, XFIXES, PARENT, emit) end)
end

--- Runs the file as its own process does, up to its exit.
local function run_as_process(world, arguments)
	local path = require("core.fs.engine.paths").driver_root() .. "/clipboard/adapters/x11_selection_watch_worker.lua"
	local held = { arg = _G.arg, exit = os.exit, stdout = io.stdout, stderr = io.stderr }
	arguments[0] = path
	world.said = ""
	local ok, failure = over_server(world, function(emit)
		_G.arg = arguments
		-- luacheck: ignore 122
		os.exit = function(status) world.status = status end
		io.stdout = { write = function(self, line, ending)
			world.ending = ending
			return emit(line) and self or nil
		end, flush = function() return true end }
		io.stderr = { write = function(_, text) world.said = world.said .. text end }
		assert(loadfile(path))()
	end)
	_G.arg, os.exit, io.stdout, io.stderr = held.arg, held.exit, held.stdout, held.stderr
	if not ok then error(failure, 0) end
end

helpers.describe("the process that listens to the clipboard under X11", function()
	helpers.it("says when it listens, then each change, and nothing of other events", function()
		local world = { events = { FIRST_EVENT, OTHER_EVENT, FIRST_EVENT }, most = 3 }
		local ok, reason = listen(world)
		helpers.assert_eq({ ok, reason }, { true, "stdout closed" })
		helpers.assert_eq(world.lines, { "ready", "change", "change" })
		helpers.assert_eq(world.asked, { WINDOW, CLIPBOARD, 1 }, "the changes of owner alone, never a content")
		helpers.assert_true(world.synced)
		helpers.assert_eq(world.closed, 1)
	end)

	helpers.it("ends when nobody reads it from the start", function()
		local world = { events = {}, most = 1 }
		helpers.assert_true((listen(world)))
		helpers.assert_eq(world.lines, { "ready" })
	end)

	helpers.it("dies with the driver, killed without warning too", function()
		local world = { events = {}, most = 1 }
		listen(world)
		helpers.assert_eq(world.bound_to, { 1, 9 })
		for _, case in ipairs({ { { bound = false }, "parent binding failed" }, { { parent = 1 }, "parent already exited" } }) do
			local ok, reason = listen(case[1])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, case[2])
			helpers.assert_eq(#case[1].lines, 0)
		end
	end)

	helpers.it("says nothing without a display or without the extension", function()
		for _, case in ipairs({ { { display = false }, "X display unavailable" },
			{ { extension = false }, "XFixes extension unavailable" } }) do
			local ok, reason = listen(case[1])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, case[2])
			helpers.assert_eq(#case[1].lines, 0)
		end
	end)

	helpers.it("refuses a library name that is a path, and a parent that is none", function()
		local emit = function() error("nothing is said") end
		helpers.assert_eq((pcall(Worker.run, "/tmp/evil.so", XFIXES, PARENT, emit)), false)
		for _, parent in ipairs({ 0, -1, 1.5 }) do helpers.assert_eq((pcall(Worker.run, X11, XFIXES, parent, emit)), false) end
	end)

	helpers.it("prints a line for each change as a process, and says on its error output why it ends", function()
		local world = { events = { FIRST_EVENT }, most = 2 }
		run_as_process(world, { X11, XFIXES, tostring(PARENT) })
		helpers.assert_eq({ world.lines, world.ending, world.status }, { { "ready", "change" }, "\n", 1 })
		helpers.assert_eq(world.said, "clipboard watch: stdout closed\n")
		world = { events = {}, display = false }
		run_as_process(world, { X11, XFIXES, tostring(PARENT) })
		helpers.assert_eq(world.status, 1)
		helpers.assert_contains(world.said, "X display unavailable")
	end)
end)
