--- tests/unit/shortcuts/engine/mouse_and_pixel/test_w5_pixel_cleanup_replacement.lua

--- ==============================================================================
--- MODULE: Pixel Capture Replaced During Cleanup
--- DESCRIPTION:
--- A capture accepted while the previous one removes its file stays owned and
--- delivers its result.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

helpers.describe("pixel capture accepted during the previous cleanup", function()
	helpers.it("stays owned and announces its image", function()
		F.with_pixel(function(fx)
			helpers.assert_eq(fx.subject.interactive_screenshot(), true)
			local nested
			fx.on_remove = function()
				fx.on_remove = nil
				nested = fx.subject.interactive_screenshot()
				return true
			end
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq(nested, true)
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
			fx.tasks[2].deliver(0, "", "")
			helpers.assert_eq(#fx.settles, 2)
		end)
	end)
end)
