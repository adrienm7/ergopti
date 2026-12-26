--- tests/unit/core/ui/adapters/test_ax_caret_raised_refusal.lua

--- ==============================================================================
--- MODULE: Raised Accessibility Refusal
--- DESCRIPTION:
--- Proves that an application which does not answer is recognised when the native
--- bridge raises the refusal as its whole text, with nothing before it.
---
--- WHY:
--- A refusal not recognised is logged as a defect, and the tooltip then asks the
--- same frozen application again at every key.
--- ==============================================================================

local helpers = require("tests.helpers")

local CARET, PERMISSION = "core.ui.adapters.ax_caret", "onboarding.adapters.accessibility_permission"
local TIMINGS = "core.timing.engine.timings"

helpers.describe("caret: a refusal the bridge raises", function()
	helpers.it("is an unanswered read, from the first letter of its text", function()
		helpers.with_stub_scope({ CARET, PERMISSION, TIMINGS }, function()
			package.loaded[PERMISSION] = { UNANSWERED_ERROR = "Messaging failed" }
			package.loaded[TIMINGS] = { ms = function() return 40 end, sec = function() return 30 end,
				count = function() return 3 end }
			local function refuse() error("Messaging failed", 0) end
			local element = { attributeValue = refuse, parameterizedAttributeValue = refuse }
			helpers.assert_eq({ require(CARET).of_element(7, element, 100) }, { nil, true })
			helpers.assert_eq(select(2, require(CARET).of_element(7, element, 100)), true)
		end)
	end)
end)

return true
