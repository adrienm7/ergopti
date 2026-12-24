--- _shared/tests/lua/settings_unused_keys/root_and_array_contract.lua

--- ==============================================================================
--- MODULE: Unused Root And Table Array Together Contract
--- DESCRIPTION:
--- One cleanup removes an unread root and an unread table array together.
--- Each selection used to be checked against the text the other had already cut.
--- ==============================================================================

return function(helpers)
	local cleans = require("tests.lua.settings_unused_keys.fixture")(helpers)

	helpers.describe("unread root and table array in one cleanup (unused-root-and-array)", function()
		helpers.it("cleans a root assignment and an array", function()
			cleans("gone.a = 1\n[hotstrings]\ntrigger_char='@'\n[[hotstrings.old_rows]]\nx = 1\n",
				{ "gone", "hotstrings.old_rows" }, "[hotstrings]\ntrigger_char='@'\n")
		end)

		helpers.it("cleans a root, an array and a leaf, whatever their order in the file", function()
			cleans("[[hotstrings.old_rows]]\nx = 1\n[hotstrings]\ntrigger_char='@'\nstale = 2 # note\n[[gone]]\na = 1\n",
				{ "gone", "hotstrings.old_rows", "hotstrings.stale" }, "[hotstrings]\ntrigger_char='@'\n")
		end)
	end)
end
