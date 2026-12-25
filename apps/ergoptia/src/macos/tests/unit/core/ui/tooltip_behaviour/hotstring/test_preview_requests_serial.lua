--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_preview_requests_serial.lua

--- ==============================================================================
--- MODULE: Preview Render Request Counter Contract
--- DESCRIPTION:
--- The keyDown dismissal compares the counter before and after a keystroke: it
--- must start at zero, grow by one for each request and never by reading it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.ui.tooltip.preview_requests"

helpers.describe("tooltip preview requests: the serial", function()
	helpers.it("starts at zero and grows by exactly one per request", function()
		helpers.with_fresh_modules({ MODULE }, function()
			local requests = require(MODULE)
			helpers.assert_eq(requests.serial(), 0)
			helpers.assert_eq(requests.serial(), 0)
			requests.note()
			helpers.assert_eq(requests.serial(), 1)
			requests.note()
			requests.note()
			helpers.assert_eq(requests.serial(), 3)
			helpers.assert_eq(select("#", requests.note()), 0)
			helpers.assert_eq(requests.serial(), 4)
		end)
	end)
end)

return true
