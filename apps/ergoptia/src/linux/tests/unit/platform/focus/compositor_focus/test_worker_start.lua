--- tests/unit/platform/focus/compositor_focus/test_worker_start.lua

--- ==============================================================================
--- MODULE: Focus workers, started as the daemon's child
--- DESCRIPTION:
--- Each worker file run as a script: the search path it builds, the literal
--- loader it installs in a packaged build, its exit status and the line it
--- leaves on stderr. The daemon reads all of them and nothing else.
--- ==============================================================================

-- The workers are LuaJIT FFI: plain Lua has nothing to run them with.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Native = require("tests.support.platform.compositor_focus_native")
local GDBus = require("tests.support.platform.compositor_focus_gdbus")
local Wayland = require("tests.support.platform.compositor_focus_wayland")

local SHARED = "/shared/lua"
local WAYLAND_LIBRARY = "libwayland-client.so.0"
local WORKERS = {
	{ module = "platform.focus.cosmic_toplevel_worker", file = "/driver/platform/focus/cosmic_toplevel_worker.lua",
		first = "missing.so.0", refused = "COSMIC toplevel worker stopped: " },
	{ module = "platform.focus.compositor_focus_worker", file = "/driver/platform/focus/compositor_focus_worker.lua",
		first = "org.example.Shell", refused = "Compositor focus worker refused: " },
}

--- The arguments the daemon gives a worker.
local function arguments_of(worker, native, first)
	return { [0] = worker.file, first or worker.first, tostring(native.parent_pid), SHARED, "5000" }
end




-- ======================================
-- ======================================
-- ======= 1/ Search Path ===============
-- ======================================
-- ======================================

--- Runs a worker whose start is refused, in an environment.
local function start(worker, environment, change)
	local native = Native.new()
	local arguments = arguments_of(worker, native)
	if change then change(arguments) end
	return Native.script(native, worker.module, arguments, environment), native
end

local LITERAL = { ERGOPTI_LITERAL_DRIVER_ROOT = "/literal/driver", ERGOPTI_LITERAL_SHARED_ROOT = "/literal/shared",
	ERGOPTI_RUNTIME_PREFIX = "/runtime" }

--- The literal environment with one more variable.
local function literal(name, value)
	local environment = { [name or ""] = value }
	for key, kept in pairs(LITERAL) do environment[key] = kept end
	return environment
end

for _, worker in ipairs(WORKERS) do
	helpers.describe("focus worker start: " .. worker.module, function()
		helpers.it("(wayland-desktop-focus) a refused start is exit status 1 and one line on stderr", function()
			local before = package.path
			local outcome, native = start(worker, nil)
			helpers.assert_eq({ outcome.code, outcome.failure }, { 1, nil })
			helpers.assert_eq(native.stderr:sub(1, #worker.refused), worker.refused)
			helpers.assert_true(native.stderr:find("[^\n]\n$") ~= nil and #native.stderr > #worker.refused + 1,
				"the reason, then the line's end: " .. native.stderr)
			helpers.assert_eq(native.stdout, "")
			helpers.assert_eq(outcome.path, "./?.lua;./?/init.lua;" .. SHARED .. "/?.lua;" .. SHARED .. "/?/init.lua;" .. before,
				"the driver's modules, then the shared ones, then the host's")
			helpers.assert_eq(outcome.installs, {}, "no literal loader outside a packaged build")
		end)

		helpers.it("(wayland-desktop-focus) without its shared modules it does not start", function()
			for _, shared in ipairs({ "", false }) do
				local outcome = start(worker, nil, function(arguments) arguments[3] = shared or nil end)
				helpers.assert_eq(outcome.code, nil)
				helpers.assert_true(tostring(outcome.failure):find("canonical shared Lua directory unavailable", 1, true) ~= nil,
					tostring(outcome.failure))
			end
		end)

		helpers.it("(wayland-desktop-focus) required as a module it starts nothing", function()
			for _, name in ipairs({ "/driver/tests/run.lua", worker.file .. ".old", false }) do
				local outcome, native = start(worker, nil, function(arguments) arguments[0] = name or nil end)
				helpers.assert_eq({ outcome.code, outcome.failure, native.stderr }, { nil, nil, "" })
				helpers.assert_eq(type(outcome.module.run), "function")
			end
			local native = Native.new()
			helpers.assert_eq(type(Native.script(native, worker.module, nil).module.run), "function", "no arguments at all")
		end)

		helpers.it("(wayland-desktop-focus) a packaged build reads its modules through the literal loader", function()
			for _, case in ipairs({
				{ literal(), nil }, { literal("ERGOPTI_LITERAL_DIRECT", "1"), "child-direct" },
				{ literal("ERGOPTI_LITERAL_DAEMON", "1"), "daemon" }, { literal("ERGOPTI_LITERAL_DAEMON", "0"), nil },
				{ literal("ERGOPTI_LITERAL_DIRECT", "0"), nil },
			}) do
				local before = package.path
				local outcome = start(worker, case[1])
				helpers.assert_eq(outcome.code, 1, tostring(outcome.failure))
				helpers.assert_eq(outcome.loader_paths,
					{ "/literal/driver/core/lifecycle/engine/literal_module_loader.lua" })
				helpers.assert_eq(outcome.installs, { { n = 4, "/literal/driver", "/literal/shared", "/runtime", case[2] } })
				helpers.assert_eq(outcome.prepends, { { { ".", ".lua" }, { ".", "/init.lua" }, { SHARED, ".lua" },
					{ SHARED, "/init.lua" } } }, "the driver's modules, then the shared ones")
				helpers.assert_eq(outcome.path, before, "the host's search path is not used")
			end
			local empty = start(worker, { ERGOPTI_LITERAL_DRIVER_ROOT = "" })
			helpers.assert_eq({ empty.code, empty.installs }, { 1, {} }, "an empty root is no packaged build")
		end)

		helpers.it("(wayland-desktop-focus) a packaged build without its shared root is refused", function()
			local outcome = start(worker, { ERGOPTI_LITERAL_DRIVER_ROOT = "/literal/driver" })
			helpers.assert_eq({ outcome.code, outcome.installs }, { nil, {} })
			helpers.assert_true(outcome.failure:find("literal shared root unavailable", 1, true) ~= nil, outcome.failure)
		end)
	end)
end




-- ======================================
-- ======================================
-- ======= 2/ Exit Status ===============
-- ======================================
-- ======================================

--- Starts the COSMIC worker against a compositor whose next step is given.
local function start_cosmic(step, refuses)
	local world = Wayland.new({ globals = { { 7, Wayland.INFO, 1 } }, first = { function(world)
		local handle = Wayland.announce(world, "notes", "app", { 2 })
		Wayland.send(world, handle, "done")
	end }, dispatches = { step } })
	world.native.stdout_refuses = refuses
	local outcome = Native.script(world.native, WORKERS[1].module, arguments_of(WORKERS[1], world.native, WAYLAND_LIBRARY))
	return outcome, world.native
end

helpers.describe("focus worker start: the COSMIC worker's end", function()
	helpers.it("(wayland-desktop-focus) prints one JSON line per record and leaves with the daemon", function()
		local outcome, native = start_cosmic(function(world) world.native.parent_pid = 1 end)
		helpers.assert_eq({ outcome.code, native.stderr }, { 0, "COSMIC toplevel worker stopped: parent exited\n" })
		local records = {}
		for line in native.stdout:gmatch("([^\n]*)\n") do
			records[#records + 1] = require("core.text.engine.json").decode(line)
		end
		helpers.assert_eq(records, { { kind = "ready", protocol = 1 },
			{ kind = "focus", class = "app", title = "notes", id = "cosmic-1" } })
	end)

	helpers.it("(wayland-desktop-focus) any other end is a failure with its reason", function()
		local lost, lost_native = start_cosmic(function() return -1 end)
		helpers.assert_eq({ lost.code, lost_native.stderr }, { 1, "COSMIC toplevel worker stopped: Wayland connection lost\n" })
		for _, how in ipairs({ "write", "flush" }) do
			local closed, closed_native = start_cosmic(function() end, how)
			helpers.assert_eq({ closed.code, closed_native.stderr }, { 1, "COSMIC toplevel worker stopped: stdout closed\n" }, how)
		end
	end)
end)

--- Starts the desktop worker on a bus whose next step is given.
local function start_desktop(step)
	local world = GDBus.new({ service = "org.kde.KWin", steps = { step } })
	return Native.script(world.native, WORKERS[2].module, arguments_of(WORKERS[2], world.native, "org.kde.KWin")),
		world.native
end

helpers.describe("focus worker start: the desktop worker's end", function()
	helpers.it("(wayland-desktop-focus) leaves with the daemon, fails on anything else", function()
		local left, left_native = start_desktop(function(world)
			world.native.parent_pid = 1
			GDBus.elapse(world, 1000)
		end)
		helpers.assert_eq({ left.code, left.failure, left_native.stderr }, { nil, nil, "" }, "the daemon's exit is no failure")
		local lost, lost_native = start_desktop(function(world)
			world.bus_closed = true
			GDBus.elapse(world, 1000)
		end)
		helpers.assert_eq({ lost.code, lost_native.stderr }, { 1, "Compositor focus worker stopped: session bus closed\n" })
	end)
end)
