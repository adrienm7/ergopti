--- tests/unit/core/ui/tooltip_behaviour/facade/test_facade_captured_cleanup.lua

--- ==============================================================================
--- MODULE: Tooltip Facade Captured Cleanup
--- DESCRIPTION:
--- Proves that a cleanup captured before an authoritative hide does nothing after
--- it, although no other surface was published meanwhile.
---
--- WHY:
--- The cleanup belongs to the surface it was captured on. After a forced hide the
--- next pixels are another owner's, and a second hide would take them away.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_facade_world")

helpers.describe("tooltip facade: a captured cleanup", function()
	helpers.it("hides the surface it was captured on, and nothing after a forced hide", function()
		for _, forced in ipairs({ "hide_forced", "hide_forced_silent" }) do
			World.run(function(facade, world)
				helpers.assert_eq(facade.capture_cleanup()(), true)
				local cleanup = facade.capture_cleanup()
				helpers.assert_eq(facade[forced](), true)
				world.take()
				helpers.assert_eq(cleanup(), false)
				helpers.assert_eq(world.take(), {})
			end)
		end
	end)
end)

return true
