--- tests/unit/keyboard/engine/rule_modules/test_action_catalogue_index.lua

--- ==============================================================================
--- MODULE: Indexing The Remap Action Catalogue
--- DESCRIPTION:
--- A dense list of actions with one id each becomes an index; anything else
--- answers no index and the reason, which names the entry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Catalogue = require("keyboard.engine.runtime.action_catalogue")

helpers.describe("Action catalogue index (action-catalogue-index)", function()
	helpers.it("indexes each action itself by its id", function()
		local copy, cut = { id = "copy" }, { id = "cut" }
		local index, err = Catalogue.index_by_id({ copy, cut })
		helpers.assert_eq({ index, err }, { { copy = copy, cut = cut } })
		helpers.assert_true(index.copy == copy and index.cut == cut)
		helpers.assert_eq({ Catalogue.index_by_id({}) }, { {} })
	end)

	local DENSE = "action catalogue must be a dense array"
	for name, case in pairs({
		["no list"] = { nil, DENSE }, ["a text"] = { "copy", DENSE },
		["a named entry"] = { { { id = "a" }, copy = { id = "copy" } }, DENSE },
		["an entry at zero"] = { { [0] = { id = "z" }, { id = "a" } }, DENSE },
		["an entry between two"] = { { { id = "a" }, { id = "b" }, [1.5] = { id = "c" } }, DENSE },
		["an entry after a gap"] = { { { id = "a" }, [5] = { id = "b" } }, DENSE },
		["an entry that is no table"] = { { { id = "a" }, "b" }, "action catalogue item 2 must be a table" },
		["an entry without an id"] = { { { id = "a" }, {} }, "action catalogue item 2 lacks a non-empty id" },
		["an empty id"] = { { { id = "" } }, "action catalogue item 1 lacks a non-empty id" },
		["a numeric id"] = { { { id = 3 } }, "action catalogue item 1 lacks a non-empty id" },
		["an id used twice"] = { { { id = "a" }, { id = "b" }, { id = "a" } }, "action catalogue has duplicate id 'a'" },
	}) do
		helpers.it("refuses " .. name, function()
			helpers.assert_eq(table.pack(Catalogue.index_by_id(case[1])), { nil, case[2], n = 2 })
		end)
	end

	helpers.it("refuses a list with a hole in the middle", function()
		-- The length of a list with a hole is either border: one of them is past it.
		helpers.assert_eq(table.pack(Catalogue.index_by_id({ { id = "a" }, nil, { id = "c" } })), { nil, DENSE, n = 2 })
		-- As many entries as the length says, one of them out of its place.
		for _, key in ipairs({ 1.5, 0, 7 }) do
			local actions = { { id = "a" }, nil, { id = "c" }, [key] = { id = "stray" } }
			helpers.assert_eq(table.pack(Catalogue.index_by_id(actions)), { nil, DENSE, n = 2 }, "key " .. key)
		end
	end)
end)
