--- tests/unit/shortcuts/engine/lifecycle/test_facade_claim_names.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Claim Names and Step Refusals
--- DESCRIPTION:
--- The facade keeps one claim name for its own layout recovery, and the log
--- says what a refused start step answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.lifecycle.facade_desk")

helpers.describe("shortcuts facade: claim names and step refusals", function()
	helpers.it("treats a claim under the layout recovery name as its own recovery", function()
		Desk.with_facade(nil, function(facade)
			helpers.assert_eq(facade.pause_bindings("layout_rebind_recovery"), true)
			helpers.assert_eq(facade.start(), true)
		end)
	end)

	helpers.it("logs the answer of the step that refused the start", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["bindings.start"] = false
			helpers.assert_eq(facade.start(), false)
			helpers.assert_true(Desk.logged(desk, "Startup step 'bindings' did not commit: false."),
				table.concat(desk.errors, "\n"))
		end)
	end)
end)
