--- tests/unit/ai/engine/remote/test_model_listing_error_level_mutation.lua

--- ==============================================================================
--- MODULE: API Model Listing Misuse Location
--- DESCRIPTION:
--- A misuse of _shared/ai/engine/api/model_listing.lua must name the line that
--- made the call, not the module and not the caller's caller.
--- ==============================================================================

local helpers = require("tests.helpers")

local Listing = require("ai.engine.api.model_listing")

helpers.describe("model_listing misuse location", function()
	local cases = {
		{ "name_parts", function() Listing.name_parts(nil, "m") end },
		{ "plan", function() Listing.plan(nil, nil) end },
	}
	for _, case in ipairs(cases) do
		helpers.it(case[1] .. " blames the line that called it", function()
			local misuse = case[2]
			local ok, message = pcall(function() misuse() end)
			helpers.assert_eq(ok, false)
			local defined = debug.getinfo(misuse, "S").linedefined
			helpers.assert_contains(tostring(message), "test_model_listing_error_level_mutation.lua:" .. defined .. ":")
		end)
	end
end)
