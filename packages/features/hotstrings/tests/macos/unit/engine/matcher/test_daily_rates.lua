--- tests/unit/hotstrings/engine/matcher/test_daily_rates.lua

--- ==============================================================================
--- MODULE: Daily Exchange Rates Adapter (macOS)
--- DESCRIPTION:
--- The request macOS sends for the rates of the day, held to the shared contract.
--- ==============================================================================

local helpers = require("tests.helpers")

local function start(adapter, world)
	return adapter.start_session({ is_quick_rates_daily = function() return world.is_on end,
		get_quick_currencies = function() return world.mode end },
		{ shortcuts_mod = { is_paused = function() return world.is_paused end } })
end

require("tests.lua.hotstrings.matcher.daily_rates_contract").run(helpers, {
	module = "hotstrings.engine.matcher.daily_rates",
	limits = { bytes = 131072, sec = 20, classify = "function" },
	modules = function(world)
		return {
			["core.network.adapters.managed_http_worker"] = { new = function(options)
				return { get = function(url, headers, callback)
					world.asked[#world.asked + 1] = { url = url, headers = headers, answer = callback,
						limits = { bytes = options.most_bytes, sec = options.timeout_sec, classify = type(options.classify) } }
					return world.is_refused ~= true
				end }
			end },
		}
	end,
	start = start,
	run_more = function(run)
		helpers.it("a request the launcher refuses is tried again after an hour", function()
			run({ is_refused = true }, function(world)
				world.ring()
				helpers.assert_eq(world.saved.value.is_unsent, true)
			end)
		end)

		helpers.it("a second start is told and costs nothing else", function()
			run({}, function(world)
				helpers.assert_nil(start(require("hotstrings.engine.matcher.daily_rates"), world))
			end)
		end)
	end,
})
