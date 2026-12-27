--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_late_completion.lua

--- ==============================================================================
--- MODULE: Transform Late Completion
--- DESCRIPTION:
--- A transaction that ends after a pause refused to cancel it only settles the
--- transform: no further stage and no failure report.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

helpers.describe("text transform: a completion after the pause", function()
	helpers.it("gives the clipboard back without reporting an abort", function()
		for _, stage in ipairs({ "copy", "paste" }) do
			Fixture.run(function(f)
				f.text.toggle_uppercase()
				if stage == "paste" then
					f.advance("read", "ab")
					f.fire(f.PASTE)
				end
				f.cancel_mode = "hold"
				helpers.assert_eq(f.text.pause_text_actions(), false, stage)
				f.cancel_mode = nil
				local timers = #f.timers
				f.complete()
				helpers.assert_eq(f.logged("error:"), 0, stage .. "\n" .. table.concat(f.logs, "\n"))
				if stage == "copy" then
					helpers.assert_eq(f.restored(), true)
					helpers.assert_eq(#f.timers, timers)
					helpers.assert_eq(f.text.has_pending_text_action(), false)
				end
			end)
		end
	end)
end)
