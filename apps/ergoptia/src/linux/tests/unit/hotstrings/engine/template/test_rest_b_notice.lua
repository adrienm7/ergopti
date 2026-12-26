--- tests/unit/hotstrings/engine/template/test_rest_b_notice.lua

--- ==============================================================================
--- MODULE: Template Refusal Without A Notice (Linux)
--- DESCRIPTION:
--- A caller that asks for no notice gets the refusal back as its answer, and the
--- desktop's own notifier is not used in its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Runner = require("hotstrings.engine.template.runner")

helpers.describe("template refusal without a notice (hotstring-templates)", function()
	helpers.it("refuses a secure field silently when notices are turned off (hotstring-templates)", function()
		local sent, outcome = 0, nil
		Seams.with_modules({ ["platform.system.notifier"] = { send = function() sent = sent + 1 end } }, function()
			outcome = Runner.fire({ template = {} }, nil, { notify = false })
		end)
		helpers.assert_eq(outcome, { ok = false, refused = true, reason = "secure_field" })
		helpers.assert_eq(sent, 0)
	end)
end)

return helpers
