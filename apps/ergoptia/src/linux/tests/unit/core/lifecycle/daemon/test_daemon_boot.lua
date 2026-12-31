--- tests/unit/core/lifecycle/daemon/test_daemon_boot.lua

--- ==============================================================================
--- MODULE: Starting The Daemon, Or Refusing To
--- DESCRIPTION:
--- The command line, every refusal before the keyboard is grabbed with the exit
--- status a service manager reads, and what an ordinary start acquires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

--- Boots with extra arguments after the ordinary ones.
local function args(...)
	local out = { "--device", "/controlled/event0", "--config", "/controlled/hotstrings" }
	for _, value in ipairs({ ... }) do out[#out + 1] = value end
	return out
end

--- Boots a daemon that must end before it grabs the keyboard.
local function refused(facts, status, body)
	World.run(facts, function(world)
		helpers.assert_eq(world.exit, status, tostring(world.failure or world.crash))
		helpers.assert_eq(world.count("hook.start"), 0, "the keyboard is never captured")
		if body then body(world) end
	end)
end

helpers.describe("the command line", function()
	helpers.it("prints its usage and leaves before touching the session", function()
		for _, flag in ipairs({ "--help", "-h" }) do
			refused({ args = { flag } }, 0, function(world)
				helpers.assert_true(world.count("print") > 5)
				helpers.assert_eq(world.called("print")[1][1]:match("^Usage: luajit %S+ %[OPTIONS%]$") ~= nil, true)
				helpers.assert_eq(world.count("settings.apply"), 0)
			end)
		end
	end)

	for _, option in ipairs({ "--config", "--device", "--pointer", "--layout", "--keymap" }) do
		helpers.it("refuses " .. option .. " without its value", function()
			for _, values in ipairs({ { option }, { option, "" }, { option, "--tray" } }) do
				refused({ args = values }, 1, function(world)
					helpers.assert_true(world.crash:find("Missing value for " .. option, 1, true) ~= nil, world.crash)
				end)
			end
		end)
	end

	helpers.it("reads every option", function()
		World.ready({ args = args("--pointer", "/dev/p", "--layout", "azerty", "--keymap", "/map", "--no-grab") },
			function(world)
				helpers.assert_eq(world.called("pointer.pin")[1], { "/dev/p" })
				helpers.assert_eq({ world.cb.layout, world.cb.intercept, world.cb.device, world.cb.pinned,
					world.cb.requireOutputBroker }, { "azerty", false, "/controlled/event0", true, false })
				helpers.assert_eq(world.config_path, "/controlled/hotstrings")
				helpers.assert_eq(world.called("layout.refresh")[1], { "/map" })
				helpers.assert_true(world.logged("info",
					"Launch options: grab=false tray=false dry_run=false verbose=false device=pinned input_family=azerty keymap=override config=custom."))
				helpers.assert_true(world.logged("info", "OBSERVE (--no-grab)"))
				helpers.assert_eq(world.called("settings.apply")[1], {})
				helpers.assert_eq(world.logged("warn", "Unknown argument"), false)
			end)
	end)

	helpers.it("grabs the detected keyboard by default", function()
		World.ready({ args = {}, env = { XKBLAYOUT = "fr" } }, function(world)
			helpers.assert_eq({ world.cb.layout, world.cb.intercept, world.cb.device, world.cb.pinned,
				world.cb.requireOutputBroker }, { "qwerty", true, "/controlled/event0", false, true })
			helpers.assert_eq(world.count("pointer.pin"), 0)
			helpers.assert_true(world.logged("info", "device=auto input_family=qwerty keymap=server config=default."))
			helpers.assert_true(world.logged("info", "INTERCEPT (device grabbed)"))
		end)
		World.ready({ env = { XKBLAYOUT = "AZERTY" } }, function(world)
			helpers.assert_eq(world.cb.layout, "azerty")
		end)
	end)

	helpers.it("says which argument it ignores, and switches to debug for --verbose or -v", function()
		for _, flag in ipairs({ "--verbose", "-v" }) do
			World.ready({ args = args(flag, "--frob") }, function(world)
				helpers.assert_eq(world.called("settings.apply")[1], { "DEBUG" })
				helpers.assert_true(world.logged("warn", "Unknown argument '--frob' — ignored."))
				helpers.assert_true(world.logged("info", "verbose=true"))
			end)
		end
		World.ready({ args = args("--dry-run", "--tray") }, function(world)
			helpers.assert_true(world.logged("info", "Dry-run mode"))
			helpers.assert_true(world.logged("info", "tray=true dry_run=true"))
		end)
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("info", "Dry-run mode"), false)
		end)
	end)
end)

helpers.describe("a start refused before the grab", function()
	helpers.it("yields to a running daemon, or refuses a broken lock", function()
		refused({ lock_acquires = false, lock_contended = true }, 75, function(world)
			helpers.assert_eq(world.called("bootstrap")[1], { "second_instance_yielded" })
		end)
		refused({ lock_acquires = false }, 78, function(world)
			helpers.assert_eq(world.called("bootstrap")[1], { "session_lock_refused" })
		end)
		refused({ lock_protects = false }, 78, function(world)
			helpers.assert_eq(world.called("bootstrap")[1], { "session_lock_refused" })
		end)
	end)

	helpers.it("needs a keyboard", function()
		refused({ args = {}, found_device = false }, 1, function(world)
			helpers.assert_true(world.logged("error", "No keyboard device found"))
			helpers.assert_eq(world.count("access.report"), 0)
		end)
		refused({ args = { "--tray" }, found_device = false, prepare = function(world)
			world.optional["tray.adapters.menu"] = {}
		end }, 1, function(world)
			helpers.assert_eq(world.count("access.report"), 1)
		end)
	end)

	helpers.it("reports a keyboard this session may not read, with the status of a new session", function()
		refused({ device_denied = true }, 77, function(world)
			helpers.assert_true(world.called("access.report")[1][2]:find("/controlled/event0 is not readable", 1, true) ~= nil)
		end)
	end)

	helpers.it("names the program the permission setup is missing", function()
		refused({ missing_program = "setfacl" }, 77, function(world)
			helpers.assert_true(world.logged("error", "needs setfacl, which is not installed"))
			helpers.assert_eq(world.called("access.report")[1][1].program, "setfacl")
		end)
	end)

	helpers.it("never grabs without a way to give the keys back", function()
		refused({ channel_opens = false }, 77, function(world)
			helpers.assert_true(world.logged("error", "Cannot open /dev/uinput"))
			helpers.assert_true(world.logged("info", "/dev/uinput unavailable"))
		end)
		World.ready({ channel_opens = false, args = args("--no-grab") }, function(world)
			helpers.assert_eq(world.count("hook.start"), 1, "observing needs no channel")
		end)
	end)

	helpers.it("refuses capture without signal handlers, or with an engine the hook kept", function()
		refused({ signals_start = false }, 1, function(world)
			helpers.assert_eq(world.count("output.open"), 0)
			helpers.assert_true(world.crash:find("Native signal handlers unavailable", 1, true) ~= nil)
		end)
		refused({ tap_hold_starts = false, tap_hold_kept = true }, 1, function(world)
			helpers.assert_true(world.crash:find("Tap-hold initialization refused", 1, true) ~= nil)
		end)
		refused({ tap_hold_starts = false, tap_hold_kept = true, prepare = function()
			package.loaded["tap_hold.engine.manager"].init = function() error("bad tap_hold.toml") end
		end }, 1, function(world)
			helpers.assert_true(world.logged("error", "Tap-hold initialization failed: "))
		end)
	end)

	helpers.it("stops when a restart refuses to restore the pause", function()
		World.run({ restores = false }, function(world)
			helpers.assert_eq(world.count("hook.start"), 0)
			helpers.assert_true(world.logged("error", "Startup refused: controlled refusal."))
		end)
	end)
end)

helpers.describe("a start refused before the grab (2)", function()
	helpers.it("ends with a failure when the hook refuses to start", function()
		World.run({ hook_starts = false }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "Keyboard hook failed to start"))
			helpers.assert_eq(world.count("loop.run"), 0)
		end)
	end)

	helpers.it("ends rather than read keys through an unpublished layout", function()
		World.run({ capture_published = false }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.crash:find("inverse publication refused", 1, true) ~= nil)
			helpers.assert_eq(world.count("loop.run"), 0)
		end)
	end)
end)
