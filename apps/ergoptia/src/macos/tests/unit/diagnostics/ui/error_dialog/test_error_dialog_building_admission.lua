--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_building_admission.lua

--- ==============================================================================
--- MODULE: Error Window Admission While Building (macOS)
--- DESCRIPTION:
--- Between the scheduled turn and the open session the window is only marked
--- busy: a settings transaction asked then is still refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")

helpers.describe("error window: admission while it is being built", function()
	helpers.it("lends no switch to a transaction that reenters the page build", function()
		Fixture.with_dialog({}, function(Dialog, world)
			local builder = package.loaded["core.ui.ui.builder"]
			local build, answers = builder.build_injected_html, {}
			builder.build_injected_html = function(...)
				answers[#answers + 1] = Dialog.scope_acquire({ pending = function() return false end })
				return build(...)
			end
			Fixture.open(Dialog, world)
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(world.windows, 1)
		end)
	end)
end)
