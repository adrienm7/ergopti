--- tests/unit/ai/engine/api/test_probe_network_report_channel.lua

--- ==============================================================================
--- MODULE: API Test Probe Log Channel
--- DESCRIPTION:
--- A refused reachability check is reported on the probe's own log channel, the
--- one a log filter selects it by.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("API test probe log channel", function()
	helpers.it("reports a refused check on llm.api_remote.probe_network", function()
		helpers.with_fresh_modules({
			"ai.engine.api.probe_network_report", "core.logger.engine.logger",
			"core.network.adapters.managed_http_worker",
		}, function()
			local channels = {}
			local logger = helpers.make_logger_stub()
			logger.error = function(channel) channels[#channels + 1] = channel end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["core.network.adapters.managed_http_worker"] = {
				new = function() return { get = function() return false end } end,
			}
			local delivered = 0
			require("ai.engine.api.probe_network_report").new(1000)("https://example.test", { status = 0 },
				function() delivered = delivered + 1 end)
			helpers.assert_eq({ channels, delivered }, { { "llm.api_remote.probe_network" }, 1 })
		end)
	end)
end)

return true
