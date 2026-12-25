--- _shared/tests/lua/core_text/toml_leaf_rows/publication_contract.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Publication Contract
--- DESCRIPTION:
--- Pins who may publish a row prepared by leaf_rows.lua: the exact row, for the
--- exact source, with the value it was prepared with, and nobody else.
--- ==============================================================================

local M = {}

local Support = require("tests.lua.core_text.toml_leaf_rows.leaf_rows_support")

local SOURCE = "[t]\ng = { a = 1, e = [] }\nold = 1\n"
local UNOWNED = "unowned TOML source-shape capability"
local CHANGED = "TOML source-shape row ownership changed"
local VALUE = "TOML source-shape desired value changed after preparation"

-- What a caller does to a prepared row, and the refusal it meets.
local TAMPERED = {
	{ "a token removed", UNOWNED, function(row) row.source_shape = nil end },
	{ "a token replaced", UNOWNED, function(row) row.source_shape = {} end },
	{ "another section", CHANGED, function(row) row.section = "u" end },
	{ "another key", CHANGED, function(row) row.key = "h" end },
	{ "a set turned into a deletion", CHANGED, function(row) row.delete = true end },
	{ "an equal but different value table", CHANGED, function(row, LeafRows) row.value = LeafRows.clone_value(row.value) end },
	{ "a value edited in place", VALUE, function(row) row.value.a = 3 end },
	{ "an array edited into a map", VALUE, function(row) row.value.e = {} end },
}

--- Pins what an untouched row is granted.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_grants(helpers, tools)
	local LeafRows, set, delete = tools.LeafRows, tools.set, tools.delete

	helpers.it("grants a prepared row its literal and its own token", function()
		local rows = LeafRows.prepare(SOURCE, { set(2, "t", "g", "a"), set({ 1 }, "t", "n"), delete("t", "old") })
		helpers.assert_eq(#rows, 3)
		helpers.assert_eq(LeafRows.publication_literal(rows[1], SOURCE), "[1]")
		helpers.assert_nil(LeafRows.publication_literal(rows[2], SOURCE), "a deletion has no literal")
		helpers.assert_eq(LeafRows.publication_literal(rows[3], SOURCE), "{ a = 2, e = [] }")
		for index, row in ipairs(rows) do
			local token = LeafRows.publication_capability(row)
			helpers.assert_type(token, "table", "row " .. index .. " has a token")
			helpers.assert_eq(rawequal(token, row.source_shape), true, "the row carries its own token")
		end
		helpers.assert_eq(rawequal(rows[1].source_shape, rows[2].source_shape), false, "tokens are not shared")
	end)

	helpers.it("leaves an ordinary row alone", function()
		local row = { section = "t", key = "g", value = {} }
		helpers.assert_nil(LeafRows.publication_literal(row, SOURCE))
		helpers.assert_nil(LeafRows.publication_capability(row))
	end)

	helpers.it("detaches the rows from the values the caller passed", function()
		local direct, folded = { 1 }, { 2 }
		local rows = LeafRows.prepare(SOURCE, { set(direct, "t", "n"), set(folded, "t", "g", "a") })
		direct[1], folded[1] = 8, 9
		helpers.assert_eq(LeafRows.publication_literal(rows[1], SOURCE), "[1]")
		helpers.assert_eq(LeafRows.publication_literal(rows[2], SOURCE), "{ a = [2], e = [] }")
	end)
end

--- Pins every refusal of a row that is not the prepared one.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_refusals(helpers, tools)
	local LeafRows, refuses, set, delete = tools.LeafRows, tools.refuses, tools.set, tools.delete

	for _, case in ipairs(TAMPERED) do
		helpers.it("refuses " .. case[1], function()
			local row = LeafRows.prepare(SOURCE, { set(2, "t", "g", "a") })[1]
			case[3](row, LeafRows)
			refuses(case[2], case[1], LeafRows.publication_literal, row, SOURCE)
		end)
	end

	helpers.it("refuses a copied row, another source and a deletion given a value", function()
		local row = LeafRows.prepare(SOURCE, { set(2, "t", "g", "a") })[1]
		local copy = {}
		for key, value in pairs(row) do copy[key] = value end
		refuses(UNOWNED, "a copied row", LeafRows.publication_literal, copy, SOURCE)
		helpers.assert_nil(LeafRows.publication_capability(copy), "a copied token grants nothing")
		refuses("TOML source-shape capability belongs to another source", "another source",
			LeafRows.publication_literal, row, SOURCE .. "\n")
		local removal = LeafRows.prepare(SOURCE, { delete("t", "old") })[1]
		removal.value = 1
		refuses(CHANGED, "a deletion given a value", LeafRows.publication_literal, removal, SOURCE)
	end)
end

--- Pins that NaN, which never equals itself, is still recognized.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_not_a_number(helpers, tools)
	local LeafRows, refuses, written, set = tools.LeafRows, tools.refuses, tools.written, tools.set

	helpers.it("publishes a leaf that is not a number", function()
		local source, nan = "[t]\nv = 1\nk = 1e2\n", 0 / 0
		helpers.assert_eq(written(source, { set(nan, "t", "v") }), "[t]\nv = nan\nk = 1e2\n", "a replaced leaf")
		helpers.assert_eq(written(source, { set(nan, "t", "n") }), "[t]\nn = nan\nv = 1\nk = 1e2\n", "a new leaf")
		for _, case in ipairs({ { nan, 1 }, { 1, nan }, { nan, nil } }) do
			local row = LeafRows.prepare(source, { set(case[1], "t", "v") })[1]
			row.value = case[2]
			refuses(CHANGED, "a value changed to or from NaN",
				LeafRows.publication_literal, row, source)
		end
	end)
end

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local tools = Support.new(helpers)
	helpers.describe("toml leaf rows edges: publication", function()
		register_grants(helpers, tools)
		register_refusals(helpers, tools)
		register_not_a_number(helpers, tools)
	end)
end

return M
