--- tests/unit/ai/engine/api/test_network_env_lookup_budget.lua

--- ==============================================================================
--- MODULE: Network Environment — Route Lookup Budget
--- DESCRIPTION:
--- The seconds a route lookup may take come from the shared inventory: a
--- positive number is used as written, anything else is refused by name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.api.network_env_world")

local NO_BUDGET = "the route inventory names no lookup budget"

--- Reads the budget from an inventory holding this JSON value.
local function budget(value)
	local field = value and ',"route_lookup_budget_seconds":' .. value or ""
	local seconds, why
	World.with({ ["route_origins.json"] = '{"clients":{}' .. field .. "}" }, function(env)
		seconds, why = env.route_lookup_budget_seconds()
	end)
	return { seconds, why }
end

helpers.describe("route lookup budget", function()
	for _, value in ipairs({ "3", "0.5", "1" }) do
		helpers.it("takes " .. value .. " seconds as written", function()
			helpers.assert_eq(budget(value), { tonumber(value) })
		end)
	end

	for label, value in pairs({ absent = false, zero = "0", negative = "-2", text = '"3"' }) do
		helpers.it("refuses a budget that is " .. label, function()
			local seconds, why = table.unpack(budget(value), 1, 2)
			helpers.assert_nil(seconds)
			helpers.assert_eq(why, NO_BUDGET)
		end)
	end
end)

return true
