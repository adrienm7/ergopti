--- tests/unit/shortcuts/engine/screenshots/test_screenshot_reading_downscale_refusal.lua

--- ==============================================================================
--- MODULE: Screen reading answers when sips refuses to start and is not gone
--- DESCRIPTION:
--- capture_image accepted the request, so its caller waits for one answer. When
--- sips refuses to start and its native task is not yet proven gone, the
--- original image must still be answered, as for every other downscale failure.
---
--- ROOT CAUSE ENCODED:
--- The cleanup of the refused process revoked the whole operation, so the
--- fallback delivery of the original image was silently dropped while the log
--- said the original was sent.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

helpers.describe("screen reading with a refused downscale", function()
	helpers.it("answers the original image while the refused process is still held", function()
		World.run({}, function(subject, f)
			local answers = {}
			subject.capture_image({ "-i" }, "gestures", 100, function(kind) answers[#answers + 1] = kind end)
			f.write(f.tasks[1], World.png(400, 40))
			f.scripts = { { start = function() return false end } }
			f.tasks[1].finish(0, "", "")
			f.tasks[2].settle()
			helpers.assert_eq(#answers, 1, "the accepted reading gets one answer")
			helpers.assert_eq(answers[1], "image")
		end)
	end)
end)
