--- tests/unit/core/lifecycle/startup/test_daemon_without_tap_holds.lua

--- ==============================================================================
--- MODULE: The Daemon Without Its Tap-Hold Engine
--- DESCRIPTION:
--- An engine that cannot start used to stop the daemon, so the user lost the menu
--- and the hotstrings as well. The daemon now goes on: it reads the keyboard,
--- expands what is typed, shows its menu, pauses and quits, and says once that the
--- keyboard is not remapped.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local BTW = { World.mapping("btw", "by the way") }

-- What stops an engine: the hook refuses it, or its settings cannot be read.
local CAUSES = {
	["a refusal"] = { starts = false },
	["an error"] = { starts = false, prepare = function()
		package.loaded["tap_hold.engine.manager"].init = function() error("bad tap_hold.toml") end
	end },
}

--- Boots the daemon without the engine, its notices recorded.
local function without(cause, names, body)
	local facts = { tap_hold_starts = false, mappings = BTW, args = { "--device", "/d", "--config", "/c", "--tray" } }
	facts.prepare = Optional.with(names, function(world)
		package.loaded["platform.system.notifier"] = { send = function(text, options)
			world.notices = world.notices or {}
			world.notices[#world.notices + 1] = { text, options.title, options.level }
			return true
		end }
		if cause.prepare then cause.prepare(world) end
	end)
	World.ready(facts, body)
end

helpers.describe("the daemon without its tap-hold engine", function()
	for name, cause in pairs(CAUSES) do
		helpers.it("reads the keyboard and expands what is typed after " .. name, function()
			without(cause, {}, function(world)
				helpers.assert_eq(world.count("hook.start"), 1)
				world.type("btw")
				helpers.assert_eq(world.screen, "by the way")
				helpers.assert_eq(world.called("taphold.withdraw"), { {} }, "nothing of the engine stays in the hook")
				helpers.assert_true(world.logged("info", "Tap-holds: unavailable, the engine did not start."))
				local I18n = require("core.i18n.engine.i18n")
				helpers.assert_eq(world.notices, { { I18n.get("startup.remap_unavailable"),
					I18n.get("startup.remap_unavailable_title"), "error" } })
			end)
		end)
	end

	helpers.it("shows the menu, without an engine to set", function()
		without(CAUSES["a refusal"], { "tray_icon", "menu_builder" }, function(world)
			world.idle()
			helpers.assert_true(world.count("menu.build") > 0)
			helpers.assert_eq(world.menu.tap_holds, nil)
		end)
		World.ready({ args = { "--device", "/d", "--config", "/c", "--tray" },
			prepare = Optional.with({ "tray_icon", "menu_builder" }) }, function(world)
			world.idle()
			helpers.assert_eq(world.menu.tap_holds, package.loaded["tap_hold.engine.manager"], "an engine that runs is offered")
			helpers.assert_eq(world.logged("info", "Tap-holds: unavailable"), false)
		end)
	end)

	helpers.it("pauses, resumes and quits", function()
		without(CAUSES["a refusal"], {}, function(world)
			local accepted = world.script.toggle_pause()
			helpers.assert_true(accepted ~= false)
			helpers.assert_true(world.script.is_paused())
			helpers.assert_eq(world.count("taphold.paused"), 0, "an engine that is not there is not asked")
			world.script.toggle_pause()
			helpers.assert_eq(world.script.is_paused(), false)
			world.signals.on_term(15)
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)
end)
