--- tests/unit/ai/engine/api/test_thinking_families_channel.lua

--- ==============================================================================
--- MODULE: Thinking Families Log Channel
--- DESCRIPTION:
--- An unreadable family table is reported on the loader's own log channel, the
--- one a log filter selects it by.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("thinking families log channel", function()
	helpers.it("reports the unreadable table on llm.thinking_families", function()
		helpers.with_fresh_modules({
			"ai.engine.api.thinking_families", "core.fs.engine.paths", "core.logger.engine.logger",
		}, function()
			local channels = {}
			local logger = helpers.make_logger_stub()
			logger.error = function(channel) channels[#channels + 1] = channel end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["core.fs.engine.paths"] = { shared_llm_path = function() return nil end }
			require("ai.engine.api.thinking_families").families()
			helpers.assert_eq(channels, { "llm.thinking_families" })
		end)
	end)
end)

return true
