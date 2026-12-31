--- tests/unit/core/lifecycle/startup/test_daemon_without_remapping.lua

--- ==============================================================================
--- MODULE: Start Without the Tap-Hold Engine Tests
--- DESCRIPTION:
--- Tap-holds that cannot start cost the remapping, never the daemon: the typing
--- features, the tray menu and the pause still work, the user reads once that the
--- keyboard is not remapped, and no owner is handed an engine that never started.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local MANAGER = "tap_hold.engine.manager"
local TRAY = { "--device", "/d", "--config", "/c", "--tray" }
local BTW = { World.mapping("btw", "by the way") }

--- Runs a daemon whose tap-holds never started, once per way they can fail.
--- @param facts table What the world adds.
--- @param body function body(world, way)
local function each_failure(facts, body)
	for _, way in ipairs({ "refuses", "raises" }) do
		local given = { tap_hold_starts = false, args = facts.args, mappings = facts.mappings }
		given.prepare = Optional.with(facts.optional or {}, function(world)
			package.loaded["tap_hold.engine.writer_start"] = function() Ports.note(world, "writer") end
			package.loaded[MANAGER].set_paused = function() error("tap-hold manager used before init()") end
			if way == "raises" then package.loaded[MANAGER].init = function() error("bad defaults.toml", 0) end end
			if facts.prepare then facts.prepare(world) end
		end)
		World.ready(given, function(world) body(world, way) end)
	end
end

helpers.describe("a daemon whose tap-holds cannot start", function()
	helpers.it("still captures the keyboard and expands what is typed", function()
		each_failure({ mappings = BTW }, function(world)
			helpers.assert_eq(world.count("hook.start"), 1)
			helpers.assert_eq(world.exit, nil)
			world.type("btw")
			helpers.assert_eq(world.screen, "by the way")
		end)
	end)

	helpers.it("says why in the log when the engine raised", function()
		each_failure({}, function(world, way)
			helpers.assert_eq(world.logged("error", "Tap-hold initialization failed: bad defaults.toml."), way == "raises")
		end)
	end)

	helpers.it("tells the user, and grays the remap features", function()
		local told
		each_failure({ prepare = function()
			told = 0
			package.loaded["tap_hold.ui.without_remapping"] = { start = function() told = told + 1 end }
		end }, function()
			helpers.assert_eq(told, 1)
		end)
		World.ready({ prepare = function()
			told = 0
			package.loaded["tap_hold.ui.without_remapping"] = { start = function() told = told + 1 end }
		end }, function()
			helpers.assert_eq(told, 0, "a remapped keyboard needs no notice")
		end)
	end)

	helpers.it("pauses and resumes without asking the engine", function()
		each_failure({}, function(world)
			world.script.toggle_pause()
			helpers.assert_eq(world.script.is_paused(), true)
			world.script.toggle_pause()
			helpers.assert_eq(world.script.is_paused(), false)
			helpers.assert_eq(world.logged("error", "Pause change listener failed"), false)
		end)
	end)

	helpers.it("gives the menu no tap-holds and the writer no file", function()
		each_failure({ args = TRAY, optional = { "tray_icon", "menu_builder" } }, function(world)
			world.idle()
			helpers.assert_eq(world.menu.tap_holds, nil)
			helpers.assert_eq(world.count("writer"), 0)
		end)
		World.ready({ args = TRAY, prepare = Optional.with({ "tray_icon", "menu_builder" }) }, function(world)
			world.idle()
			helpers.assert_true(rawequal(world.menu.tap_holds, package.loaded[MANAGER]))
		end)
	end)
end)

return helpers
