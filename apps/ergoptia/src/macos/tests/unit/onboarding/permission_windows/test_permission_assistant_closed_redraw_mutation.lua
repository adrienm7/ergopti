--- tests/unit/onboarding/permission_windows/test_permission_assistant_closed_redraw_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant, Closed While A View Is Decorated
--- DESCRIPTION:
--- A window that goes away while its next view is being prepared, whether the
--- user or the flow closed it, is never drawn on afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_assistant_mutation_fixture")

local with_assistant, view, row = F.with_assistant, F.view, F.row

--- Opens a ready window, then closes it from inside the decoration of an update.
--- @param close function close(window, ports)
local function updated_while_closing(close)
	with_assistant(function(assistant, ctx)
		local window, ports = F.show(assistant, ctx)
		ctx.post({ action = "ready" })
		local drawn = #window.scripts
		helpers.assert_true(drawn > 0, "the page is ready and drawn")
		local closed = false
		ctx.target = function()
			if not closed then
				closed = true
				close(window, ports)
			end
			return F.APP_PATH
		end
		ports.update_window(view({ row("accessibility", "missing") }))
		helpers.assert_eq(closed, true, "the window closed during the update")
		helpers.assert_eq(#window.scripts, drawn)
	end)
end

helpers.describe("permissions assistant closed during an update", function()
	helpers.it("does not draw on a window the user closed", function()
		updated_while_closing(function(window) window.spec.on_close() end)
	end)

	helpers.it("does not draw on a window the flow closed", function()
		updated_while_closing(function(_, ports) ports.close_window() end)
	end)
end)
