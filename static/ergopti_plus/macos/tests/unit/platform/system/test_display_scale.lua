--- tests/unit/platform/system/test_display_scale.lua

--- ==============================================================================
--- MODULE: Display Scale Adapter Tests (macOS)
--- DESCRIPTION:
--- Reads the backing scale of the pointer's screen through the documented
--- hs.mouse and hs.screen return shapes, and answers unknown for a screen that
--- disappeared, a mode without a scale or a raising query.
---
--- ROOT CAUSE ENCODED:
--- A drawn library button must record the scale it was captured at; a wrong 1
--- on a Retina screen would resize every match wrongly, so an unreadable scale
--- must stay unknown instead.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("display scale adapter (macOS)", function()
	helpers.it("reads the scale of the screen under the pointer and tolerates what it cannot read", function()
		local mode = { w = 1440, h = 900, scale = 2 }
		local screen = { currentMode = function() return mode end }
		local raising = false
		local adapter = helpers.load_with_stubs("platform.system.display_scale", {
			mouse = { getCurrentScreen = function()
				if raising then error("no pointer screen") end
				return screen
			end },
		})
		helpers.assert_eq(adapter.pointer_screen_scale(), 2, "a Retina screen")
		mode = { w = 1920, h = 1080, scale = 1 }
		helpers.assert_eq(adapter.pointer_screen_scale(), 1, "an external display")
		mode = { w = 1920, h = 1080 }
		helpers.assert_nil(adapter.pointer_screen_scale(), "a mode without a scale")
		mode = { scale = 0 }
		helpers.assert_nil(adapter.pointer_screen_scale(), "a zero scale")
		screen = nil
		helpers.assert_nil(adapter.pointer_screen_scale(), "a disconnected screen")
		raising = true
		helpers.assert_nil(adapter.pointer_screen_scale(), "a raising query")
	end)
end)
