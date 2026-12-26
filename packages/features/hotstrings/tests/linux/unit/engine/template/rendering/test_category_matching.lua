--- tests/unit/hotstrings/engine/template/rendering/test_category_matching.lua

--- ==============================================================================
--- MODULE: Hotstring Template Category Matching
--- DESCRIPTION:
--- The palette rows `{random:#category}` can draw from: a category named by its
--- id, its label or a section, rows without a section included.
--- ==============================================================================

local helpers = require("tests.helpers")

local Draws = require("hotstrings.engine.template.draws")

local ENTRIES = {
	{ id = 1, category = "emojis", category_label = "Emoji", trigger = "a" },
	{ id = 2, category = "personal", category_label = "Mine", trigger = "b" },
}
local RECORDS = { {}, { section = "Greetings" } }

--- The triggers a category names.
local function triggers(category)
	local out = {}
	for index, row in ipairs(Draws.matching(ENTRIES, RECORDS, category)) do out[index] = row.trigger end
	return out
end

helpers.describe("template category matching (hotstring-templates)", function()
	helpers.it("names rows by id, label or section, in any letter case", function()
		helpers.assert_eq(triggers("EMOJIS"), { "a" })
		helpers.assert_eq(triggers("emoji"), { "a" })
		helpers.assert_eq(triggers("greetings"), { "b" })
		helpers.assert_eq(triggers("mine"), { "b" })
		helpers.assert_eq(triggers("none"), {})
	end)
end)
