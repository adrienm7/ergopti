--- tests/unit/onboarding/permissions_flow/test_permissions_flow_refresh_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Reopening Probe
--- DESCRIPTION:
--- While a new session asks which grants concern this Mac, the view holds only
--- what this session already answered: never the rows of the previous one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow

helpers.describe("permissions flow: applicability of a new session", function()
	helpers.it("shows no row of the previous session while probing", function()
		with_flow(function(h)
			local seen
			local genuine = h.ports.applicable
			local probing = false
			h.ports.applicable = function(id)
				if probing and seen == nil then seen = h.current.view().rows end
				return genuine(id)
			end
			h.current = h.Flow.new(h.ports)
			h.current.open()
			helpers.assert_true(#h.current.view().rows > 0)
			h.current.close("user")
			probing = true
			h.current.open()
			helpers.assert_eq(seen, {})
		end)
	end)
end)
