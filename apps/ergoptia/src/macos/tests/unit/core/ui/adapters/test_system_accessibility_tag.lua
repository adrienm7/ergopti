--- tests/unit/core/ui/adapters/test_system_accessibility_tag.lua

--- ==============================================================================
--- MODULE: System Accessibility Log Tag
--- DESCRIPTION:
--- Proves that the settings nobody could read are reported under the tag of the
--- module that reads them.
---
--- WHY:
--- A bug report is filtered by tag: a line without one is not found by the person
--- who looks for why the transparency setting was ignored.
--- ==============================================================================

local helpers = require("tests.helpers")

local ADAPTER, LOGGER = "core.ui.adapters.system_accessibility", "core.logger.engine.logger"
local TIMINGS = "core.timing.engine.timings"

helpers.describe("system accessibility: settings that cannot be read", function()
	helpers.it("are reported under the tag of the module", function()
		helpers.with_stub_scope({ ADAPTER, LOGGER, TIMINGS }, function()
			local tags = {}
			package.loaded[LOGGER] = helpers.make_logger_stub()
			package.loaded[LOGGER].warn = function(tag) tags[#tags + 1] = tag end
			package.loaded[TIMINGS] = { sec = function() return 5 end }
			_G.hs = { screen = {} }
			require(ADAPTER).display_settings(1)
			helpers.assert_eq(tags, { "system_accessibility" })
		end)
	end)
end)

return true
