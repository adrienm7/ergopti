--- tests/unit/keyboard/engine/regeneration/test_token_raises.lua

--- ==============================================================================
--- MODULE: Lease Token That Raises
--- DESCRIPTION:
--- A regeneration asks the lease controller for its token once everything else
--- is admitted. A controller that raises there must end the request like any
--- other refusal: the caller is answered once, nothing is built, and the next
--- request and the next layout change work.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local with_remap = Fixture.with_remap

helpers.describe("a regeneration whose lease token cannot be read", function()
	helpers.it("is refused once, and leaves the next one free", function()
		with_remap(nil, function(remap, calls, ports)
			local token = ports.lease.token
			ports.lease.token = function() error("the controller is gone") end
			local answers = {}
			local accepted = remap.regenerate(function(ok, reason) answers[#answers + 1] = { ok, reason } end)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(answers, { { false, "token-unavailable" } })
			helpers.assert_eq(#calls.builds, 0)
			helpers.assert_eq(calls.log_count("error", "the controller is gone"), 1)

			ports.lease.token = token
			helpers.assert_eq(remap.regenerate(), true)
			helpers.assert_eq(#calls.builds, 1)
		end)
	end)
end)
