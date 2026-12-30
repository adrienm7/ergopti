--- tests/unit/menu/ui/controller/test_menu_accessibility_controller_mut.lua

--- ==============================================================================
--- MODULE: Menu Controller Accessibility Wiring
--- DESCRIPTION:
--- The menu-bar tooltip names the missing permission, and the menu redraws when
--- the event taps open or close.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

helpers.describe("menu controller accessibility", function()
	helpers.it("names the missing permission and redraws once it is granted", function()
		local Gate = require("keyboard.adapters.event_tap_gate")
		local ok, reason = pcall(World.run, function(w)
			Gate.close("controller fixture")
			w.prime()
			w.clear()
			Gate.open("controller fixture")
			helpers.assert_eq(w.count("hs.timer.doAfter"), 1, "the grant asks for a refresh")
			Gate.close("controller fixture")
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:startup.permission_missing")
		end)
		Gate.open("controller fixture")
		if not ok then error(reason, 0) end
	end)
end)

return true
