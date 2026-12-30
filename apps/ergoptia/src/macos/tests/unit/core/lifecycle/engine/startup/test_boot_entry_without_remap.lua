--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_without_remap.lua

--- ==============================================================================
--- MODULE: Boot Without the Remap Engine Tests
--- DESCRIPTION:
--- A remap engine that cannot load costs the remapping, never the app: the menu,
--- the settings and the updates stay reachable, the user reads that the keyboard
--- is not remapped, and nothing of the remapping is left half installed. An
--- engine that loaded and then refused its start still ends the boot.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local ENGINE = "keyboard.engine"
local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
local EMULATION = "layouts.engine.registry.emulation"
local LEASE = "keyboard.adapters.karabiner.lease_controller"
local NOTICES = "core.ui.engine.notifications"
local STATUS = "tap_hold.ui.tap_holds_status"
local CONTROL = "shortcuts.engine.start_script_control"

--- A boot whose remap engine cannot load.
local function without_engine(modules)
	return World.booted({ refuse = { [ENGINE] = true }, modules = modules })
end

--- The remap facade the menu was given.
local function menu_remap(world)
	return world:calls("menu.ui.start")[1][7]
end

helpers.describe("a remap engine that cannot load", function()
	helpers.it("leaves the app running, with its menu", function()
		local world = without_engine()
		helpers.assert_contains(world:logged("error", "keyboard.engine failed to load"), "refused to load")
		helpers.assert_true(world:called("menu.ui.start"))
		helpers.assert_true(world:logged("info", "boot SUCCESSFUL") ~= nil)
		helpers.assert_eq(world:called(COORDINATOR .. ".request_exit"), false)
		helpers.assert_eq(world.exits, {})
	end)

	helpers.it("tells the user once that the keyboard is not remapped", function()
		local world = without_engine()
		helpers.assert_eq(#world.notifications, 1)
		local notice = world.notifications[1]
		helpers.assert_contains(notice.title, "startup.remap_unavailable_title")
		helpers.assert_contains(notice.body, "startup.remap_unavailable")
		helpers.assert_eq(notice.kind, "error")
		helpers.assert_nil(world:logged("error", "notice was not shown"), "a shown notice is not reported as lost")
	end)

	helpers.it("says in the log when that notice could not be shown", function()
		local world = without_engine({ [NOTICES] = { notify = function() return false, "no banner" end } })
		helpers.assert_contains(world:logged("error", "notice was not shown"), "no banner")
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	helpers.it("leaves no part of the remapping installed", function()
		local world = without_engine()
		helpers.assert_eq(world:called(EMULATION .. ".set_caps_lock_relay"), false)
		helpers.assert_eq(world:called(LEASE .. ".start"), false)
		helpers.assert_nil(world.gate_listener, "no rule deploy waits for the event taps")
		helpers.assert_eq(world:calls(CONTROL)[1][4], nil)
	end)

	helpers.it("grays the remap rows and gives the menu a remapping that is off", function()
		local world = without_engine()
		local registered = world:calls(STATUS .. ".register_capability")[1]
		helpers.assert_eq({ n = registered.n, remap = registered[1] }, { n = 1 })
		helpers.assert_eq(menu_remap(world).get_enabled(), false)
	end)

	helpers.it("gives the menu the engine itself when it loads", function()
		local world = World.booted()
		helpers.assert_true(rawequal(menu_remap(world), world.loaded[ENGINE]))
		helpers.assert_eq(world.notifications, {})
	end)
end)

helpers.describe("a remap engine that loads and then refuses", function()
	helpers.it("still ends the boot", function()
		local world = World.booted({ modules = { [ENGINE] = { init = function() return false end } } })
		helpers.assert_eq(world:calls(COORDINATOR .. ".request_exit")[1][2], 70)
		helpers.assert_eq(world:called("menu.ui.start"), false)
	end)
end)
