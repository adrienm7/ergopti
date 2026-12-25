--- tests/unit/settings/publication/test_preferences_transaction_blame_mutation.lua

--- ==============================================================================
--- MODULE: Menu Preferences Transaction, Missing Runtime Snapshot
--- DESCRIPTION:
--- The refusal of a transformed save that acknowledges no runtime snapshot is
--- reported against the commit that ran the acknowledgement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_transaction_mutation_fixture")

helpers.describe("preferences transaction missing runtime snapshot", function()
	helpers.it("blames the commit that received no runtime snapshot", function()
		Fixture.with_module(function(M)
			local preferences = Fixture.preferences_double({ { true, {} } })
			local world = Fixture.bind(M, { snapshot_view = function() end }, preferences)
			local ok, failure = pcall(world.save)
			helpers.assert_eq(ok, false)
			local line = tonumber(tostring(failure):match("preferences_transaction%.lua:(%d+): "))
			local commit = debug.getinfo(M.commit, "S")
			helpers.assert_true(line ~= nil and line > commit.linedefined and line < commit.lastlinedefined,
				tostring(failure))
		end)
	end)
end)
