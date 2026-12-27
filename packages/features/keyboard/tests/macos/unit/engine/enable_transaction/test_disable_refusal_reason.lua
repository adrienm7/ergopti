--- tests/unit/keyboard/engine/enable_transaction/test_disable_refusal_reason.lua

--- ==============================================================================
--- MODULE: Reason Of A Refused Disable
--- DESCRIPTION:
--- When Karabiner cannot be switched off, the earlier state comes back and the
--- caller is told why it failed. The success of that return is not the reason:
--- a refusal explained by « ready » tells the user nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.remap_transaction_fixture")

--- Refuses a disable, answers the return to the earlier state, and lists what
--- the caller was told.
--- @param reason string|nil What the lease controller gives as its reason.
--- @param restored boolean Whether the earlier state came back.
--- @param detail string|nil What that return answers.
local function refused_disable(reason, restored, detail)
	local answers = {}
	with_fixture(function(fixture)
		local remap, calls = fixture.load_enabled_remap()
		local answer_return
		remap.regenerate = function(on_done) answer_return = on_done; return true end
		remap.set_enabled(false, function(ok, told) answers[#answers + 1] = { ok, told } end)
		calls.stop_callback(false, reason)
		helpers.assert_eq(answers, {}, "the caller waits for the earlier state")
		answer_return(restored, detail)
		helpers.assert_eq(remap.get_enabled(), true)
	end)
	return answers
end

helpers.describe("a refused disable", function()
	helpers.it("gives the controller's reason", function()
		helpers.assert_eq(refused_disable("fence-lost", true, "ready"), { { false, "fence-lost" } })
		helpers.assert_eq(refused_disable("fence-lost", false, "deploy-failed"), { { false, "fence-lost" } })
	end)

	helpers.it("gives the reason of a failed return when the controller had none", function()
		helpers.assert_eq(refused_disable(nil, false, "deploy-failed"), { { false, "deploy-failed" } })
	end)

	helpers.it("never gives the success of the return as its reason", function()
		helpers.assert_eq(refused_disable(nil, true, "ready"), { { false, "disable-failed" } })
	end)
end)
