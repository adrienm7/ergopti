--- _shared/tests/lua/core_text/toml_leaf_rows/operations_contract.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Operations Contract
--- DESCRIPTION:
--- Pins the operations leaf_rows.lua refuses, those it leaves to the batch
--- writer to refuse, and the exact bytes the accepted ones leave in a file.
--- ==============================================================================

local M = {}

local Support = require("tests.lua.core_text.toml_leaf_rows.leaf_rows_support")

local set, delete = Support.set, Support.delete
local BOM = string.char(0xEF, 0xBB, 0xBF)

local shape, segment = "leaf operation needs a table and a key at ", "leaf path segments must be non-empty strings"
local intent = "leaf operation sets or deletes at "
local good = set(1, "t", "k")

-- Source, operations, exact refusal.
local REJECTED = {
	{ nil, {}, "leaf rows need the exact source bytes" },
	{ "", nil, "leaf rows need an operation array" },
	{ "", "ab", "leaf rows need an operation array" },
	{ "a=[\n", {}, "TOML source cannot be scanned: unterminated TOML assignment" },
	{ "a=1\na=2\n", {}, "TOML source is malformed" },
	{ "", { "ab" }, shape .. "1" },
	{ "", { {} }, shape .. "1" },
	{ "", { { path = "ab", value = 1 } }, shape .. "1" },
	{ "", { good, set(1, "t") }, shape .. "2" },
	{ "", { set(1, "", "k") }, segment },
	{ "", { set(1, "t", "") }, segment },
	{ "", { set(1, "t", 5) }, segment },
	{ "", { set(nil, "t", "k") }, intent .. "1" },
	{ "", { good, { path = { "t", "j" }, value = false, delete = true } }, intent .. "2" },
	{ "", { { path = { "t", "k" }, delete = "yes" } }, intent .. "1" },
}

--- Pins the refusal of malformed arguments.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_arguments(helpers, tools)
	local LeafRows, refuses = tools.LeafRows, tools.refuses

	helpers.it("refuses malformed arguments with the exact reason", function()
		for index = 1, #REJECTED do
			local case = REJECTED[index]
			refuses(case[3], "case " .. index .. " (" .. case[3] .. ")", LeafRows.prepare, case[1], case[2])
		end
		helpers.assert_eq(LeafRows.prepare("", {}), {}, "no operation plans no row")
	end)
end

--- Pins the operations that contradict the source or each other.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_contradictions(helpers, tools)
	local LeafRows, refuses, planned, batch = tools.LeafRows, tools.refuses, tools.planned, tools.batch

	helpers.it("refuses to write across a scalar, even false", function()
		for _, scalar in ipairs({ "false", "1", "'s'" }) do
			refuses("TOML leaf path crosses a scalar: a", "crossing " .. scalar, LeafRows.prepare,
				"[t]\ng = { a = " .. scalar .. " }\n", { set(1, "t", "g", "a", "b") })
		end
		refuses("TOML array receipt cannot discard named or invalid slots", "a name inside an array",
			LeafRows.prepare, "[t]\ng = [1]\n", { set(1, "t", "g", "a") })
	end)

	helpers.it("refuses a new header leaf both set and deleted, as an existing one", function()
		for _, key in ipairs({ "new", "k" }) do
			local source = "[t]\nk = 1\n"
			local ok, detail, candidate = batch(source, LeafRows.prepare(source, { set(2, "t", key), delete("t", key) }))
			helpers.assert_eq(ok, false, key)
			helpers.assert_eq(detail, "Invalid update row at index 2: logical key is duplicated", key)
			helpers.assert_nil(candidate, key)
		end
	end)

	helpers.it("leaves contradictions with a header table to the writer, which refuses them", function()
		local contradictions = {
			{ "[t]\ns = 1\n", { set(2, "t", "s", "x") }, { "[t.s] x = 2" } },
			{ "[t.g]\nk = 1\n", { set(1, "t", "g", "x:y"), set(2, "t", "g", "x:y", "b") },
				{ "[t.g] x:y = 1", '[t.g."x:y"] b = 2' } },
		}
		for _, case in ipairs(contradictions) do
			local lines, rows = planned(case[1], case[2])
			helpers.assert_eq(lines, case[3], "each operation keeps its own row")
			local ok, detail, candidate = batch(case[1], rows)
			helpers.assert_eq(ok, false, "a key cannot be both a value and a table")
			helpers.assert_eq(detail, "the batch cannot address the destination without ambiguous TOML keys")
			helpers.assert_nil(candidate, "a refusal offers no bytes")
		end
	end)
end

--- Pins the bytes of the file around a planned change.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_bytes(helpers, tools)
	local written = tools.written

	helpers.it("changes only the planned bytes of the file", function()
		helpers.assert_eq(written(BOM .. "[t]\r\ng = { f = 1.0, e = [], m = {} }\r\nk = 0x1F # hex\r\n",
			{ set(2, "t", "g", "x:y") }),
			BOM .. "[t]\r\ng = { e = [], f = 1.0, m = {  }, \"x:y\" = 2 }\r\nk = 0x1F # hex\r\n",
			"the mark, the line ends, the kinds and the neighbour stay")
		helpers.assert_eq(written(BOM .. "[t]\ng = { a = 1 }\nk = 1e2\n", { delete("t", "g", "a") }),
			BOM .. "[t]\nk = 1e2\n", "the emptied container leaves no line")
	end)
end

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local tools = Support.new(helpers)
	helpers.describe("toml leaf rows edges: operations", function()
		register_arguments(helpers, tools)
		register_contradictions(helpers, tools)
		register_bytes(helpers, tools)
	end)
end

return M
