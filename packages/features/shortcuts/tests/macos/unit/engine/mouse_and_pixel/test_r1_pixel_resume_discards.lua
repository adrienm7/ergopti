--- tests/unit/shortcuts/engine/mouse_and_pixel/test_r1_pixel_resume_discards.lua

--- ==============================================================================
--- MODULE: Pixel Capture Ended By A Resume
--- DESCRIPTION:
--- A resume that finds a capture still running ends it without replaying it,
--- even when the task reports its completion from inside its termination.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

helpers.describe("pixel capture completing while a resume ends it", function()
	for _, action in ipairs({ "interactive_screenshot", "copy_pixel_color" }) do
		helpers.it("discards the result of " .. action, function()
			F.with_pixel(function(fx)
				helpers.assert_eq(fx.subject[action](), true)
				local task = fx.tasks[1]
				task.on_terminate = function() task.deliver(0, "", "") end
				helpers.assert_eq(fx.subject.resume_pixel_actions(), true)
				helpers.assert_eq(#fx.tasks, 1)
				helpers.assert_eq(#fx.settles, 0)
				helpers.assert_eq(#fx.notifications, 0)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
			end)
		end)
	end
end)
