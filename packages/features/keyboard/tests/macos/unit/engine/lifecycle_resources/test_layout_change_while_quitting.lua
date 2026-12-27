--- tests/unit/keyboard/engine/lifecycle_resources/test_layout_change_while_quitting.lua

--- ==============================================================================
--- MODULE: Layout Change While Quitting
--- DESCRIPTION:
--- Once a quit or a reload has revoked the remap, a change of keyboard layout is
--- no longer its concern: refreshing would bind shortcuts again in a driver that
--- is ending.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

helpers.describe("a layout change", function()
	helpers.it("arms a refresh while the remap runs", function()
		fixture.with_running(nil, function(_, world)
			world.change_layout("layout-b")
			helpers.assert_eq(#world.layout_timers, 1)
		end)
	end)

	helpers.it("arms nothing once the remap was revoked", function()
		fixture.with_running(nil, function(engine, world)
			engine.revoke("quit")
			world.change_layout("layout-b")
			helpers.assert_eq(#world.layout_timers, 0)
			helpers.assert_eq(world.count("shortcuts.rebind_for_layout"), 0)
		end)
	end)
end)
