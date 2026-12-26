--- tests/unit/metrics/ui/test_statistics_tray_defects.lua

--- ==============================================================================
--- MODULE: Statistics Controls The Tray Must Keep Working (Linux)
--- DESCRIPTION:
--- While statistics are collected, the list of applications that are never
--- recorded can be opened, as on the two other systems; and a panel readout
--- switched off then on again shows the speed, whatever that speed is.
--- ==============================================================================

local H = require("tests.helpers")
local Menu = require("tests.support.metrics.menu_world")
local Readout = require("tests.support.metrics.readout_world")

H.describe("statistics tray controls", function()
	H.it("the excluded applications can be opened while collecting (menu-excluded-usable)", function()
		Menu.with({ apps = { "kate" }, enabled = true }, function(menu)
			H.assert_true(not menu.row("1 application").disabled, "the row is grayed while it matters")
		end)
	end)

	H.it("switched off and on again, the readout shows the same speed (panel-reshown)", function()
		Readout.readout({}, function(W, readout)
			readout.tick(Readout.typing(40, 100), 100)
			H.assert_eq(readout.stop(), true)
			H.assert_eq(readout.start(), true)
			readout.tick(Readout.typing(40, 101), 101)
			H.assert_eq(#W.items, 2, "the panel has no item although the user is typing")
		end)
	end)
end)
