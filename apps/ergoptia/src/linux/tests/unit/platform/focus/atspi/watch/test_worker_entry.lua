--- tests/unit/platform/focus/atspi/watch/test_worker_entry.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Entry Tests
--- DESCRIPTION:
--- The worker's file started by the daemon: when it runs, where it finds the
--- driver's modules, installed or packaged, and how it reports a run that ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Entry = require("tests.support.platform.atspi_watch.entry")
local Process = require("tests.support.platform.atspi_watch.worker")

local MODULE = "platform.focus.atspi_focus_watch_worker"
local Files = require("tests.support.platform.module_files")
local LOADER_FILE = Files.below_driver("core.lifecycle.engine.literal_module_loader")

--- Starts the worker's file with a scripted process.
--- @return table seen What the file did.
--- @return table world The process it ran, if it ran.
local function start(options, script)
	local world = Process.new()
	world.script = script
	local seen = Entry.load({ module = MODULE, modules = world.modules, environment = options.environment,
		arguments = options.arguments or Process.arguments(options.shared), arg0 = options.arg0 })
	return seen, world
end

--- The environment of a packaged application, with some of it changed.
local function packaged(changes)
	local environment = { ERGOPTI_LITERAL_DRIVER_ROOT = "/app/driver", ERGOPTI_LITERAL_SHARED_ROOT = "/app/shared",
		ERGOPTI_RUNTIME_PREFIX = "/app/runtime" }
	for name, value in pairs(changes or {}) do environment[name] = value end
	return environment
end

helpers.describe("resident focus worker file: a started worker", function()
	helpers.it("watches with the daemon's own arguments and searches the driver first", function()
		local before = package.path
		local seen, world = start({ shared = "/shared lua" })
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(world.kinds(), { "unknown", "ready", "snapshot" })
		helpers.assert_eq(seen.path, "./?.lua;./?/init.lua;/shared lua/?.lua;/shared lua/?/init.lua;" .. before)
		helpers.assert_nil(seen.exit_code, "a completed run ends normally")
		helpers.assert_eq(seen.errors, "")
		helpers.assert_eq(seen.installs, {}, "an installed driver uses the interpreter's own search")
	end)

	helpers.it("ends with a failure status and says so when the run lost its authority", function()
		for name, script in pairs({
			lost = function(world) world.a11y_bus = nil; world.advance(Process.HEARTBEAT_MS) end,
			failed = function() error("injected loop failure", 0) end,
		}) do
			local seen = start({ shared = "/shared" }, script)
			helpers.assert_eq(seen.exit_code, 1, name)
			helpers.assert_true(seen.errors:match("%S.*\n$") ~= nil, name .. ": one line on the error output")
		end
	end)

	helpers.it("refuses to start without the shared Lua folder", function()
		for name, shared in pairs({ missing = false, empty = "" }) do
			local seen, world = start({ shared = shared or nil })
			helpers.assert_true(tostring(seen.failure):find("shared Lua", 1, true) ~= nil, name .. ": " .. tostring(seen.failure))
			helpers.assert_eq(world.frames, {}, name)
		end
	end)
end)

helpers.describe("resident focus worker file: a required module", function()
	helpers.it("runs nothing when another program loads it", function()
		for name, options in pairs({
			daemon = { arg0 = "/opt/driver/main.lua" },
			prefixed = { arg0 = "/opt/not_atspi_focus_watch_worker.lua" },
			suffixed = { arg0 = "/opt/atspi_focus_watch_worker.lua.bak" },
			dotless = { arg0 = "/opt/atspi_focus_watch_workerxlua" },
			nameless = { arg0 = false },
			numbered = { arg0 = 7 },
		}) do
			options.shared = "/shared"
			local before = package.path
			local seen, world = start(options)
			helpers.assert_nil(seen.failure, name)
			helpers.assert_eq(world.frames, {}, name)
			helpers.assert_eq(seen.path, before, name .. ": the search path is left alone")
			helpers.assert_eq(type(seen.worker.run), "function", name)
		end
		local world = Process.new()
		local seen = Entry.load({ module = MODULE, modules = world.modules })
		helpers.assert_nil(seen.failure, "a program without arguments")
		helpers.assert_eq(world.frames, {})
	end)
end)

helpers.describe("resident focus worker file: a packaged application", function()
	helpers.it("installs the application's own module loader before anything else", function()
		for _, case in ipairs({
			{ {}, nil },
			{ { ERGOPTI_LITERAL_DIRECT = "1" }, "child-direct" },
			{ { ERGOPTI_LITERAL_DAEMON = "1" }, "daemon" },
			{ { ERGOPTI_LITERAL_DIRECT = "1", ERGOPTI_LITERAL_DAEMON = "1" }, "child-direct" },
			{ { ERGOPTI_LITERAL_DIRECT = "0", ERGOPTI_LITERAL_DAEMON = "0" }, nil },
		}) do
			local seen = start({ environment = packaged(case[1]), arg0 = "/app/main.lua", shared = "/app/shared" })
			helpers.assert_nil(seen.failure)
			helpers.assert_eq(seen.loaded_files, { "/app/driver" .. LOADER_FILE })
			local install = seen.installs[1]
			helpers.assert_eq({ install[1], install[2], install[3] }, { "/app/driver", "/app/shared", "/app/runtime" })
			helpers.assert_eq(install[4], case[2])
			helpers.assert_eq(#seen.prepends, 0, "a required module does not change the search")
		end
	end)

	helpers.it("searches literal folders when started, and leaves the search path alone", function()
		local before = package.path
		local seen, world = start({ environment = packaged(), shared = "/app/shared;?" })
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(#world.frames, 3)
		helpers.assert_eq(seen.prepends, { { { ".", ".lua" }, { ".", "/init.lua" },
			{ "/app/shared;?", ".lua" }, { "/app/shared;?", "/init.lua" } } })
		helpers.assert_eq(seen.path, before)
	end)

	helpers.it("refuses a package without its shared folder, and an empty root is no package", function()
		local environment = packaged()
		environment.ERGOPTI_LITERAL_SHARED_ROOT = nil
		local seen = start({ environment = environment, shared = "/app/shared" })
		helpers.assert_true(tostring(seen.failure):find("shared root", 1, true) ~= nil, tostring(seen.failure))
		seen = start({ environment = packaged({ ERGOPTI_LITERAL_DRIVER_ROOT = "" }), arg0 = "/app/main.lua", shared = "/shared" })
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(seen.installs, {})
	end)
end)
