--- tests/unit/settings/publication/test_preferences_transaction_blame.lua

--- ==============================================================================
--- MODULE: Preferences Transaction, Whom a Refusal Blames
--- DESCRIPTION:
--- A save that acknowledges no runtime snapshot is a fault of whoever
--- acknowledged the commit, so the error names that place and not the
--- transaction.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_transaction_mutation_fixture")

helpers.describe("preferences transaction: the blame of a missing runtime snapshot", function()
	helpers.it("points at the code that acknowledged the commit", function()
		Fixture.with_module(function(Transaction)
			local world = Fixture.bind(Transaction, { snapshot_view = function() end })
			Transaction.commit = function(_, _, _, _, _, _, _, on_commit)
				on_commit({ disk = true }, nil)
				return true
			end
			local ok, failure = pcall(world.save)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find(
				"test_preferences_transaction_blame%.lua:%d+: a transformed save must acknowledge") ~= nil,
				tostring(failure))
		end)
	end)
end)
