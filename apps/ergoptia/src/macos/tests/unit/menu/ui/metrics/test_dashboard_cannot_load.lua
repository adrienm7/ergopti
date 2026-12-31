--- tests/unit/menu/ui/metrics/test_dashboard_cannot_load.lua

--- ==============================================================================
--- MODULE: Metrics Menu, A Dashboard That Cannot Load
--- DESCRIPTION:
--- A click on a page whose module is broken does nothing; it must not raise in
--- the menu, whatever the module raised.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menu = require("tests.support.metrics.metrics_menu_fixture")
local COMMAND = require("settings._generated.keys").COMMAND

helpers.describe("Metrics menu: a dashboard that cannot load", function()
	helpers.it("leaves the click silent when the module raises true", function()
		with_menu({}, function(world)
			package.loaded["metrics.ui.metrics_apps"] = nil
			local before = package.preload["metrics.ui.metrics_apps"]
			package.preload["metrics.ui.metrics_apps"] = function() error(true, 0) end
			local ok, raised = pcall(world.commands[COMMAND.SHOW_APPS])
			package.preload["metrics.ui.metrics_apps"] = before
			helpers.assert_eq(ok, true, tostring(raised))
		end)
	end)
end)
