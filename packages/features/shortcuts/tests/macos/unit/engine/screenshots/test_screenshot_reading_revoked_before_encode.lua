--- tests/unit/shortcuts/engine/screenshots/test_screenshot_reading_revoked_before_encode.lua

--- ==============================================================================
--- MODULE: Screen reading revoked before encoding
--- DESCRIPTION:
--- A pause that lands while the failed downscale is reported leaves the image
--- unread: it is neither encoded nor handed to the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

helpers.describe("screen reading revoked before encoding", function()
	helpers.it("encodes nothing once the downscale report paused the reading", function()
		local encoded, answers = {}, {}
		local opts = { encode = function(data) encoded[#encoded + 1] = data return "B64" end }
		World.run(opts, function(subject, f)
			subject.capture_image({ "-i" }, "gestures", 100, function(kind) answers[#answers + 1] = kind end)
			f.write(f.tasks[1], World.png(400, 40))
			f.tasks[1].finish(0, "", "")
			f.on_log = function(_, line)
				if line:find("could not be downscaled", 1, true) then subject.pause_screenshot_actions("gestures") end
			end
			f.tasks[2].finish(5, "", "sips stderr")
			helpers.assert_contains(f.log("info"), "sips exit 5: sips stderr")
			helpers.assert_eq(#encoded, 0, "a paused reading is never encoded")
			helpers.assert_eq(#answers, 0)
		end)
	end)
end)
