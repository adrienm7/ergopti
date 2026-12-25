--- tests/unit/menu/ui/controller/test_menu_refresh_failure_log.lua

--- ==============================================================================
--- MODULE: Menu Controller Refresh Failure Report
--- DESCRIPTION:
--- A coalesced refresh that raises leaves the previous menu on screen: the log
--- must say so and name the reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

--- Runs one coalesced refresh and returns the error lines it wrote.
--- @param refused boolean Whether the click gate refuses the new menu.
--- @return table lines
local function errors_of_refresh(refused)
	local lines
	World.run(function(w)
		w.prime()
		local ctx = w.last("Builder.generate")[1]
		w.clear()
		ctx.updateMenu()
		if refused then w.on["gate.wrap"] = function() error("no gate", 0) end end
		w.refresh()
		lines = w.lines("error")
	end)
	return lines
end

helpers.describe("menu controller refresh failure report", function()
	helpers.it("logs why the previous menu stays", function()
		helpers.assert_eq(errors_of_refresh(true), { "Menu refresh failed; the previous menu stays: no gate." })
	end)

	helpers.it("says nothing about a refresh that succeeds", function()
		helpers.assert_eq(errors_of_refresh(false), {})
	end)
end)

return true
