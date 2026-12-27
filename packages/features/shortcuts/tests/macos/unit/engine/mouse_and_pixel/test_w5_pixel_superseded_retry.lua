--- tests/unit/shortcuts/engine/mouse_and_pixel/test_w5_pixel_superseded_retry.lua

--- ==============================================================================
--- MODULE: Pixel Capture Superseded Task Retry
--- DESCRIPTION:
--- A task superseded by a pause while it was being launched stays canceled: the
--- next pause says nothing new and the next action asks it to end again.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

helpers.describe("pixel capture superseded during its launch", function()
	for _, case in ipairs({
		{ name = "while it is built", during = function(task, pause) pause(); return task end },
		{ name = "while it starts", during = function(task, pause)
			task.on_start = pause
			return task
		end },
	}) do
		helpers.it("is never reauthorized when paused " .. case.name, function()
			F.with_pixel(function(fx)
				fx.on_native = function(task)
					fx.on_native = nil
					task.probe = function() return true end
					return case.during(task, fx.subject.pause_pixel_actions)
				end
				helpers.assert_eq(fx.subject.interactive_screenshot(), false)
				fx.subject.pause_pixel_actions("gestures")
				local asked = fx.tasks[1].terminations
				helpers.assert_eq(fx.subject.resume_pixel_actions("gestures"), true)
				helpers.assert_eq(fx.subject.interactive_screenshot("gestures"), false)
				helpers.assert_eq(fx.tasks[1].terminations, asked + 1)
				helpers.assert_eq(fx.subject.pause_pixel_actions(), false)
				helpers.assert_eq(fx.count("warn", "cancelled by"), 1)
			end)
		end)
	end
end)
