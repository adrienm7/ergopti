--- _shared/tests/lua/core_text/toml_leaf_rows/provenance_contract.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Provenance Contract
--- DESCRIPTION:
--- Pins what a value decoded by leaf_rows.lua remembers of its source: where it
--- came from, how the file spelled it, and that nothing is kept alive for it.
--- ==============================================================================

local M = {}

local Support = require("tests.lua.core_text.toml_leaf_rows.leaf_rows_support")

--- Pins the origin a decoded value and its clones carry.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_origins(helpers, tools)
	local LeafRows = tools.LeafRows

	helpers.it("tells where a decoded value came from, and nothing about other values", function()
		local source = "[t]\nlist = [{ k = [] }]\nmap = {}\n"
		local document, shapes = LeafRows.decode_source(source)
		helpers.assert_eq(LeafRows.source_origin(document), { source = source, path = {}, array = false })
		helpers.assert_eq(LeafRows.source_origin(document.t.list), { source = source, path = { "t", "list" }, array = true })
		helpers.assert_eq(LeafRows.source_origin(document.t.list[1]),
			{ source = source, path = { "t", "list", 1 }, array = false })
		helpers.assert_eq(LeafRows.source_origin(document.t.list[1].k),
			{ source = source, path = { "t", "list", 1, "k" }, array = true })
		helpers.assert_eq(LeafRows.source_origin(document.t.map), { source = source, path = { "t", "map" }, array = false })
		helpers.assert_eq(shapes.arrays[document.t.list], true, "the shapes describe the returned document")
		helpers.assert_nil(LeafRows.source_origin({}), "an ordinary table has no origin")
		helpers.assert_nil(LeafRows.source_origin("t"), "a scalar has no origin")
		LeafRows.source_origin(document.t.list).path[1] = "forged"
		helpers.assert_eq(LeafRows.source_origin(document.t.list).path, { "t", "list" },
			"the returned path is a copy")
	end)

	helpers.it("exposes neither document nor evidence for a malformed source", function()
		local document, shapes = LeafRows.decode_source("a=1\na=2\n")
		helpers.assert_nil(document)
		helpers.assert_nil(shapes)
	end)

	helpers.it("clones cycles, shared tables and table keys, and carries the origin along", function()
		local shared, key = { 1 }, { "key" }
		local value = { first = shared, second = shared, [key] = true, off = false }
		value.self = value
		local copy = LeafRows.clone_value(value)
		helpers.assert_eq(copy == value, false, "the copy is detached")
		helpers.assert_eq(copy.self == copy, true, "a cycle points into the copy")
		helpers.assert_eq(copy.first, { 1 })
		helpers.assert_eq(copy.first == shared, false, "children are detached")
		helpers.assert_eq(copy.first == copy.second, true, "a shared table stays shared")
		helpers.assert_eq(copy.off, false)
		helpers.assert_nil(copy[key], "a table key is detached too")
		local copied_key
		for candidate in pairs(copy) do if type(candidate) == "table" then copied_key = candidate end end
		helpers.assert_eq(copied_key, { "key" })
		helpers.assert_eq(LeafRows.clone_value("text"), "text")
		local document = LeafRows.decode_source("[t]\nlist = []\n")
		helpers.assert_eq(LeafRows.source_origin(LeafRows.clone_value(document).t.list),
			{ source = "[t]\nlist = []\n", path = { "t", "list" }, array = true })
	end)
end

--- Pins the literal written for decoded and ordinary values.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_literals(helpers, tools)
	local LeafRows, refuses = tools.LeafRows, tools.refuses

	helpers.it("writes unchanged source values as the file spelled them", function()
		local source = "v = { day = 2026-10-05, e = [], f = 1.0, h = 0xFF, i = 1, m = {}, n = [1e2, []], s = 1e2 }\n"
		local document, shapes = LeafRows.decode_source(source)
		-- The exposed evidence is a caller's to break; the literal must not follow it.
		shapes.numbers[document.v].f.token = "9"
		shapes.strings[document.v].day.token = "'9'"
		shapes.arrays[document.v.e] = nil
		local spelled = "{ day = 2026-10-05, e = [], f = 1.0, h = 0xFF, i = 1, m = {  }, n = [1e2, []], s = 1e2 }"
		helpers.assert_eq(LeafRows.value_literal(document.v), spelled)
		helpers.assert_eq(LeafRows.value_literal(LeafRows.clone_value(document.v)), spelled, "a clone keeps the spelling")
		helpers.assert_eq(LeafRows.value_literal({ kept = document.v.n, fresh = {} }),
			"{ fresh = {  }, kept = [1e2, []] }", "evidence is found below an ordinary table")
		document.v.s, document.v.day = 101, "2026-10-06"
		helpers.assert_eq(LeafRows.value_literal(document.v),
			'{ day = "2026-10-06", e = [], f = 1.0, h = 0xFF, i = 1, m = {  }, n = [1e2, []], s = 101 }',
			"a changed value loses its old spelling")
	end)

	helpers.it("writes ordinary values without inventing an array", function()
		helpers.assert_eq(LeafRows.value_literal({}), "{  }", "an empty table is a map")
		helpers.assert_eq(LeafRows.value_literal("a\"b"), '"a\\"b"')
		helpers.assert_eq(LeafRows.value_literal(false), "false")
		local shared = { 1 }
		helpers.assert_eq(LeafRows.value_literal({ a = shared, b = shared }), "{ a = [1], b = [1] }",
			"a table used twice is no cycle")
		local cycle = {}
		cycle.child = { back = cycle }
		refuses("TOML source-shape value contains a cycle", "a cycle", LeafRows.value_literal, cycle)
	end)
end

--- Pins that neither registry keeps its keys alive.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_lifetime(helpers, tools)
	local LeafRows, set = tools.LeafRows, tools.set

	helpers.it("keeps no document or prepared row alive", function()
		local alive = setmetatable({}, { __mode = "v" })
		-- A separate function, so that no local of this one still holds them.
		local function produce()
			-- The locals hold both until here: a collection may run at any allocation.
			local document = LeafRows.decode_source("[t]\ng = { a = 1 }\n")
			local row = LeafRows.prepare("[t]\ng = { a = 1 }\n", { set(2, "t", "g", "a") })[1]
			alive.document, alive.row = document, row
			helpers.assert_eq(type(alive.document) .. type(alive.row), "tabletable", "both were produced")
		end
		produce()
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(alive.document, "provenance is weak")
		helpers.assert_nil(alive.row, "publications are weak")
	end)
end

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local tools = Support.new(helpers)
	helpers.describe("toml leaf rows edges: provenance", function()
		register_origins(helpers, tools)
		register_literals(helpers, tools)
		register_lifetime(helpers, tools)
	end)
end

return M
