--- tests/unit/onboarding/permission_windows/test_permission_assistant_reentry_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant, Closed While Built
--- DESCRIPTION:
--- The window goes away while it is still being built: the flow's close deletes
--- nothing that does not exist yet, and a window opened in answer to that close
--- survives the failure of the first build.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_assistant_mutation_fixture")

local with_assistant, view, row = F.with_assistant, F.view, F.row

helpers.describe("permissions assistant closed while built", function()
	helpers.it("deletes nothing when the flow closes a window that has no view yet", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			ctx.build = function(window)
				ports.close_window()
				return window
			end
			ports.show_window(view({}), false)
			local errors = {}
			for _, line in ipairs(ctx.log) do
				if tostring(line):find("deletion raised", 1, true) then errors[#errors + 1] = line end
			end
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("keeps the window opened while a closed one then fails to build", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			local building = true
			ctx.build = function(window)
				if not building then return window end
				building = false
				window.spec.on_close()
				helpers.assert_eq(ports.show_window(view({}), false), true)
				return nil
			end
			helpers.assert_eq(ports.show_window(view({}), false), false)
			local kept = ctx.windows[2]
			ports.raise_window()
			helpers.assert_eq(kept.shows, 1, "the second window is still the assistant's")
			ports.close_window()
			helpers.assert_eq(kept.deletes, 1)
		end)
	end)
end)
