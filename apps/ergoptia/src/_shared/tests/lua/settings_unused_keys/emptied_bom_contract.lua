--- _shared/tests/lua/settings_unused_keys/emptied_bom_contract.lua

--- ==============================================================================
--- MODULE: Byte-Order Mark Of An Emptied Configuration Contract
--- DESCRIPTION:
--- A cleanup that empties the file keeps its byte-order mark.
--- The mark belongs to the file, not to the first line the cleanup cut.
--- ==============================================================================

return function(helpers)
	local Engine = require("settings.engine.migration.unused_keys")
	local BOM = string.char(0xEF, 0xBB, 0xBF)
	local cleans = require("tests.lua.settings_unused_keys.fixture")(helpers)

	helpers.describe("byte-order mark of an emptied file (unused-emptied-bom)", function()
		helpers.it("keeps the mark when the last section goes", function()
			local cleaned, removed = Engine.remove_from_source(BOM .. "[old]\r\nx = 1\r\n",
				{ { section = "old", key = "x", value = "1", kind = "section", path = { "old", "x" } } })
			helpers.assert_eq({ cleaned, removed }, { BOM, 1 })
		end)

		helpers.it("keeps the mark when a leaf cut on its own empties the text after a root", function()
			cleans(BOM .. "[hotstrings.old]\nx = 1\n[[gone]]\na = 1\n", { "gone", "hotstrings.old.x" }, BOM)
		end)

		helpers.it("adds no mark to a file without one", function()
			cleans("[hotstrings.old]\nx = 1\n", { "hotstrings.old.x" }, "")
		end)
	end)
end
