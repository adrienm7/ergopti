--- tests/unit/hotstrings/engine/expander/test_daily_rates.lua

--- ==============================================================================
--- MODULE: Daily Exchange Rates Adapter (Linux)
--- DESCRIPTION:
--- The request Linux sends for the rates of the day, held to the shared contract.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.matcher.daily_rates_contract").run(helpers, {
	module = "hotstrings.engine.expander.daily_rates",
	limits = { bytes = 65536, ms = 20000, https_only = true, follow_redirects = false },
	modules = function(world)
		return {
			["core.network.adapters.http_client"] = { get = function(url, headers, options, callback)
				world.asked[#world.asked + 1] = { url = url, headers = headers, answer = callback,
					limits = { bytes = options.max_body_bytes, ms = options.timeout_ms, https_only = options.https_only,
						follow_redirects = options.follow_redirects } }
			end },
			["hotstrings.engine.word_reset"] = { quick_rates_daily = function() return world.is_on end,
				answer_mode = function() return world.mode end },
		}
	end,
	start = function(adapter, world)
		adapter.start({ is_paused = function() return world.is_paused end })
		return adapter
	end,
})
