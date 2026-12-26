--- _shared/tests/lua/settings_unused_keys/implied_parent_contract.lua

--- ==============================================================================
--- MODULE: Unused Table Array Under An Implied Parent Contract
--- DESCRIPTION:
--- The cleanup removes a table array whose parent no header declares.
--- Removing such an array takes the parent it implied out of the document too;
--- a parent with a header of its own, or with other content, stays.
--- ==============================================================================

return function(helpers)
	local cleans = require("tests.lua.settings_unused_keys.fixture")(helpers)

	helpers.describe("unused table array under an implied parent (unused-array-implied-parent)", function()
		helpers.it("cleans an array that is all its root holds", function()
			cleans("[[hotstrings.old_rows]]\nx = 1\n", { "hotstrings.old_rows" }, "")
		end)

		helpers.it("cleans an array that is all its implied parent holds, under a declared root", function()
			cleans("[hotstrings]\ntrigger_char='@'\n[[hotstrings.old.rows]]\nx = 1\n",
				{ "hotstrings.old.rows" }, "[hotstrings]\ntrigger_char='@'\n")
		end)

		helpers.it("cleans two arrays sharing implied parents", function()
			cleans("[[hotstrings.old.a.rows]]\nx = 1\n[[hotstrings.old.b.rows]]\nx = 2\n",
				{ "hotstrings.old.a.rows", "hotstrings.old.b.rows" }, "")
		end)

		helpers.it("keeps a parent its own header declares", function()
			cleans("[hotstrings.old]\n[[hotstrings.old.rows]]\nx = 1\n", { "hotstrings.old.rows" }, "[hotstrings.old]\n")
		end)
	end)
end
