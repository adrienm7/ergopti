--- tests/unit/hotstrings/engine/template/parsing/test_results_storage.lua

--- ==============================================================================
--- MODULE: Template Results In The Editor And The Draw
--- DESCRIPTION:
--- What a personal file may store of the other results of an entry, and which
--- result a random entry types next.
--- ==============================================================================

local helpers = require("tests.helpers")

local Results = require("hotstrings.engine.template.results")

local function upper(text) return text:upper() end

helpers.describe("template results in a personal file (hotstring-templates)", function()
	helpers.it("saves texts and a mode, and a bare value written by hand", function()
		helpers.assert_eq(Results.saveable({ alternatives = { "b" }, pick = "random" }), true)
		helpers.assert_eq(Results.saveable({ alternatives = "b" }), true)
		helpers.assert_eq(Results.saveable({}), true)
	end)

	helpers.it("saves no structure the file cannot hold", function()
		helpers.assert_eq(Results.saveable({ pick = {} }), false)
		helpers.assert_eq(Results.saveable({ alternatives = { 1 } }), false)
		helpers.assert_eq(Results.saveable({ alternatives = { name = "b" } }), false)
		helpers.assert_eq(Results.saveable({ alternatives = { {} } }), false)
	end)

	helpers.it("stores each text as the writer does and no empty list", function()
		local list, pick = Results.stored({ alternatives = { "b", "c" }, pick = "random" }, upper)
		helpers.assert_eq(table.concat(list, ","), "B,C")
		helpers.assert_eq(pick, "random")
		list, pick = Results.stored({ alternatives = {}, pick = "choose" }, upper)
		helpers.assert_eq(list, nil)
		helpers.assert_eq(pick, "choose")
		list, pick = Results.stored({ alternatives = "b", pick = "random" }, upper)
		helpers.assert_eq(list, "b")
		helpers.assert_eq(pick, "random")
	end)
end)

helpers.describe("template results drawn at random (hotstring-templates)", function()
	--- Draws with a random source that answers one bound of what it is asked.
	local function draw(count, last, highest)
		return Results.draw(count, last, function(low, high) return highest and high or low end)
	end

	helpers.it("never gives the last one again while there is another", function()
		helpers.assert_eq(draw(3, 1, false), 2)
		helpers.assert_eq(draw(3, 2, false), 1)
		helpers.assert_eq(draw(3, 2, true), 3)
		helpers.assert_eq(draw(3, 3, true), 2)
		helpers.assert_eq(draw(1, 1, true), 1)
	end)

	helpers.it("draws among all when the list got shorter", function()
		helpers.assert_eq(draw(2, 3, true), 2)
		helpers.assert_eq(draw(2, nil, true), 2)
	end)
end)
