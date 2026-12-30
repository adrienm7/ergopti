--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_guard_port.lua

--- ==============================================================================
--- MODULE: Linux Tap-Holds Submenu, the answer of the edit capture
--- DESCRIPTION:
--- An edit starts only under a guard the manager hands out as a function. Any
--- other answer is refused and told, and nothing is opened or written, even
--- when the answer could be called.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")

helpers.describe("tap_hold (linux): a capture that answers no guard function", function()
	helpers.it("refuses the edit although the answer can be called", function()
		Fixture.with_menu({}, function(world)
			world.manager.capture_configuration_edit = function()
				return setmetatable({}, { __call = function() return true end })
			end
			world.rows = require("tap_hold.ui.menu_tap_holds").build(world.ctx).submenu
			Fixture.key_row(world, "tab").menu[3].fn()
			helpers.assert_eq({ #world.picker.opens, #world.writer.calls, #world.dialogs.errors }, { 0, 0, 1 })
		end)
	end)
end)
