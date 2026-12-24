--- _shared/tests/lua/core_text/toml_leaf_rows_edges_contract.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Edges Contract
--- DESCRIPTION:
--- Pins _shared/core/text/engine/toml_codec/leaf_rows.lua: the provenance a
--- decoded value keeps, the exact literals and rows planned from it, who may
--- publish a prepared row, and every refusal. File bytes are checked through
--- the real batch writer.
--- ==============================================================================

local M = {}

local BOM = string.char(0xEF, 0xBB, 0xBF)

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
	local Writer = require("core.text.engine.toml_codec.writer")

	--- Asserts a refusal by its exact message, without the source position.
	--- @param reason string Expected message.
	--- @param label string What is promised.
	--- @param fn function Refused call, given the remaining arguments.
	local function refuses(reason, label, fn, ...)
		local ok, detail = pcall(fn, ...)
		helpers.assert_eq(ok, false, label .. " is refused")
		helpers.assert_eq((tostring(detail):gsub("^.-:%d+: ", "")), reason, label)
	end

	--- Plans operations and renders each row as one comparable line.
	--- @param source string Exact source bytes.
	--- @param operations table Leaf operations.
	--- @return table lines `[section] key = literal` or `[section] key deleted`.
	--- @return table rows Prepared rows.
	local function planned(source, operations)
		local rows = LeafRows.prepare(source, operations)
		local lines = {}
		for index, row in ipairs(rows) do
			local literal = LeafRows.publication_literal(row, source)
			if row.delete then
				helpers.assert_nil(row.value, "a deletion row carries no value")
				helpers.assert_nil(literal, "a deletion row has no literal")
			end
			lines[index] = "[" .. row.section .. "] " .. row.key
				.. (row.delete and " deleted" or " = " .. tostring(literal))
		end
		return lines, rows
	end

	--- Applies operations through the batch writer.
	--- @param source string Exact source bytes.
	--- @param operations table Leaf operations.
	--- @return string candidate Exact resulting bytes.
	local function written(source, operations)
		local ok, detail, candidate = Writer.prepare_batch("/virtual/leaf_rows_edges.toml",
			LeafRows.prepare(source, operations), { read_with_status = function() return source, "ok" end })
		helpers.assert_eq(ok, true, tostring(detail))
		return candidate
	end

	local function set(value, ...) return { path = { ... }, value = value } end
	local function delete(...) return { path = { ... }, delete = true } end

	helpers.describe("toml leaf rows edges: provenance", function()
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
	end)

	helpers.describe("toml leaf rows edges: publication", function()
		local source = "[t]\ng = { a = 1, e = [] }\nold = 1\n"

		helpers.it("grants a prepared row its literal and its own token", function()
			local rows = LeafRows.prepare(source, { set(2, "t", "g", "a"), set({ 1 }, "t", "n"), delete("t", "old") })
			helpers.assert_eq(#rows, 3)
			helpers.assert_eq(LeafRows.publication_literal(rows[1], source), "[1]")
			helpers.assert_nil(LeafRows.publication_literal(rows[2], source), "a deletion has no literal")
			helpers.assert_eq(LeafRows.publication_literal(rows[3], source), "{ a = 2, e = [] }")
			for index, row in ipairs(rows) do
				local token = LeafRows.publication_capability(row)
				helpers.assert_type(token, "table", "row " .. index .. " has a token")
				helpers.assert_eq(rawequal(token, row.source_shape), true, "the row carries its own token")
			end
			helpers.assert_eq(rawequal(rows[1].source_shape, rows[2].source_shape), false, "tokens are not shared")
		end)

		helpers.it("leaves an ordinary row alone", function()
			local row = { section = "t", key = "g", value = {} }
			helpers.assert_nil(LeafRows.publication_literal(row, source))
			helpers.assert_nil(LeafRows.publication_capability(row))
		end)

		local UNOWNED = "unowned TOML source-shape capability"
		local CHANGED = "TOML source-shape row ownership changed"
		local VALUE = "TOML source-shape desired value changed after preparation"
		local cases = {
			{ "a token removed", UNOWNED, function(row) row.source_shape = nil end },
			{ "a token replaced", UNOWNED, function(row) row.source_shape = {} end },
			{ "another section", CHANGED, function(row) row.section = "u" end },
			{ "another key", CHANGED, function(row) row.key = "h" end },
			{ "a set turned into a deletion", CHANGED, function(row) row.delete = true end },
			{ "an equal but different value table", CHANGED, function(row) row.value = LeafRows.clone_value(row.value) end },
			{ "a value edited in place", VALUE, function(row) row.value.a = 3 end },
			{ "an array edited into a map", VALUE, function(row) row.value.e = {} end },
		}
		for _, case in ipairs(cases) do
			helpers.it("refuses " .. case[1], function()
				local row = LeafRows.prepare(source, { set(2, "t", "g", "a") })[1]
				case[3](row)
				refuses(case[2], case[1], LeafRows.publication_literal, row, source)
			end)
		end

		helpers.it("refuses a copied row, another source and a deletion given a value", function()
			local row = LeafRows.prepare(source, { set(2, "t", "g", "a") })[1]
			local copy = {}
			for key, value in pairs(row) do copy[key] = value end
			refuses(UNOWNED, "a copied row", LeafRows.publication_literal, copy, source)
			helpers.assert_nil(LeafRows.publication_capability(copy), "a copied token grants nothing")
			refuses("TOML source-shape capability belongs to another source", "another source",
				LeafRows.publication_literal, row, source .. "\n")
			local removal = LeafRows.prepare(source, { delete("t", "old") })[1]
			removal.value = 1
			refuses(CHANGED, "a deletion given a value", LeafRows.publication_literal, removal, source)
		end)

		helpers.it("detaches the rows from the values the caller passed", function()
			local direct, folded = { 1 }, { 2 }
			local rows = LeafRows.prepare(source, { set(direct, "t", "n"), set(folded, "t", "g", "a") })
			direct[1], folded[1] = 8, 9
			helpers.assert_eq(LeafRows.publication_literal(rows[1], source), "[1]")
			helpers.assert_eq(LeafRows.publication_literal(rows[2], source), "{ a = [2], e = [] }")
		end)
	end)

	helpers.describe("toml leaf rows edges: planning", function()
		helpers.it("refuses malformed arguments with the exact reason", function()
			local shape, segment = "leaf operation needs a table and a key at ", "leaf path segments must be non-empty strings"
			local intent = "leaf operation sets or deletes at "
			local good = set(1, "t", "k")
			local rejected = {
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
			for index = 1, #rejected do
				local case = rejected[index]
				refuses(case[3], "case " .. index .. " (" .. case[3] .. ")", LeafRows.prepare, case[1], case[2])
			end
			helpers.assert_eq(LeafRows.prepare("", {}), {}, "no operation plans no row")
		end)

		local cases = {
			{ "two segments are enough, and false is a value", "", { set(false, "t", "k") }, { "[t] k = false" } },
			{ "a quoted key directly below an absent table stays a row", "", { set(1, "new", "x:y") }, { "[new] x:y = 1" } },
			{ "bare characters are letters, digits, dash and underscore", "[t]\n",
				{ set(1, "t", "g", "aZ09_-") }, { "[t.g] aZ09_- = 1" } },
			{ "a quoted name inside a table path is rendered quoted", "", { set(1, "n", "x:y", "on") }, { '[n."x:y"] on = 1' } },
			{ "the first absent ancestor below the root table becomes the container", "",
				{ set(1, "n", "g", "h", "x:y") }, { '[n] g = { h = { "x:y" = 1 } }' } },
			{ "an existing ancestor is kept and the next one created", "[n.g]\nk = 1\n",
				{ set(1, "n", "g", "h", "i", "x:y") }, { '[n.g] h = { i = { "x:y" = 1 } }' } },
			{ "an existing table takes the quoted key as a row", "[n.g]\nk = 1\n",
				{ set(1, "n", "g", "x y") }, { "[n.g] x y = 1" } },
			{ "a bare sibling written first joins the created container", "[n]\nk = 1\n",
				{ set(1, "n", "g", "a"), set(2, "n", "g", "x.y"), set(3, "n", "k") },
				{ "[n] k = 3", '[n] g = { a = 1, "x.y" = 2 }' } },
			{ "a bare name with an accent is quoted", "[n]\n", { set(1, "n", "g", "é") }, { '[n] g = { "é" = 1 }' } },
			{ "a deletion creates no container", "[n]\nk = 1\n",
				{ delete("n", "g", "x:y"), set(1, "n", "g", "a") }, { "[n.g] a = 1" } },
			{ "rows come first, then containers in order of first use", "[t]\nb = { x = 1 }\na = { x = 1 }\n",
				{ set(2, "t", "b", "x"), set(0, "t", "z"), set(2, "t", "a", "x"), set(3, "t", "b", "y") },
				{ "[t] z = 0", "[t] b = { x = 2, y = 3 }", "[t] a = { x = 2 }" } },
			{ "replacing a whole inline table is a row", "[t]\ng = { a = 1 }\n",
				{ set({ b = 2 }, "t", "g") }, { "[t] g = { b = 2 }" } },
			{ "an inline table is found at any depth, shallowest first", "[t.u]\ng = { a = { b = 1 } }\n",
				{ set(2, "t", "u", "g", "a", "b"), set(3, "t", "u", "g", "n", "m", "x:y") },
				{ '[t.u] g = { a = { b = 2 }, n = { m = { "x:y" = 3 } } }' } },
			{ "an empty inline table is filled", "[t]\ng = {}\n", { set(1, "t", "g", "a") }, { "[t] g = { a = 1 }" } },
			{ "names that only join to the same text are different paths", "[t]\nab = { x = 1 }\n",
				{ set(2, "t", "a", "b", "x") }, { "[t.a.b] x = 2" } },
			-- U+0001 is legal in a quoted name, so it cannot separate two segments.
			{ "a control character in a name separates nothing", '["t\\u0001a"]\nb = { x = 1 }\n',
				{ set(2, "t", "a", "b", "x") }, { "[t.a.b] x = 2" } },
			{ "an assignment before any header is no inline container", "g = { x = 1 }\n[t]\nh = { x = 1 }\n",
				{ set(2, "g", "x"), set(2, "t", "h", "x") }, { "[g] x = 2", "[t] h = { x = 2 }" } },
			{ "an inline table under another header is not this one", "[u]\ng = { x = 1 }\n",
				{ set(2, "t", "g", "x") }, { "[t.g] x = 2" } },
			{ "a dotted assignment to a scalar is an ordinary row", "[t]\ng.a = 1\n",
				{ set(2, "t", "g", "a") }, { "[t.g] a = 2" } },
			{ "a header leaf is deleted by a row", "[t]\nk = false\n", { delete("t", "k") }, { "[t] k deleted" } },
			{ "a string is never searched for a leaf", "[t]\ns = 'abc'\n", { delete("t", "s", "len") }, {} },
			{ "a deletion through nothing plans nothing", "", { delete("t", "s", "k") }, {} },
			{ "an emptied parent goes, its neighbour stays", "[t]\ng = { a = { b = { c = 1 } }, k = 0 }\n",
				{ delete("t", "g", "a", "b", "c") }, { "[t] g = { k = 0 }" } },
			{ "pruning stops at the first parent still in use", "[t]\ng = { a = { b = { c = 1 }, d = 2 } }\n",
				{ delete("t", "g", "a", "b", "c") }, { "[t] g = { a = { d = 2 } }" } },
			{ "a container left empty is deleted whole", '["x:y"]\ng = { a = { b = 1 } }\n',
				{ delete("x:y", "g", "a", "b") }, { '["x:y"] g deleted' } },
			{ "deletions add up before the container is judged", "[t]\ng = { a = 1, b = 2 }\n",
				{ delete("t", "g", "a"), delete("t", "g", "b") }, { "[t] g deleted" } },
			{ "a deletion below a map replaced by an empty one keeps the replacement", "[t]\ng = { a = { b = { c = 1 } } }\n",
				{ set({}, "t", "g", "a"), delete("t", "g", "a", "b", "c") }, { "[t] g = { a = {  } }" } },
			{ "setting an empty map prunes nothing", "[t]\ng = { a = 1 }\n",
				{ set({}, "t", "g", "n", "m") }, { "[t] g = { a = 1, n = { m = {  } } }" } },
			-- The source holds neither name, so only the batch itself says what is left to remove.
			{ "a new leaf set then deleted is not written", "[t]\ng = { a = 1 }\n",
				{ set(1, "t", "g", "n"), delete("t", "g", "n") }, { "[t] g = { a = 1 }" } },
			{ "a new branch set then deleted from its top is not written", "[t]\ng = { a = 1 }\n",
				{ set(1, "t", "g", "n", "x"), delete("t", "g", "n") }, { "[t] g = { a = 1 }" } },
			{ "a new container emptied again is not created", "[t]\nk = 1\n",
				{ set(1, "t", "n", "x:y"), delete("t", "n", "x:y") }, {} },
			{ "a deletion written before the set changes nothing", "[t]\ng = { a = 1 }\n",
				{ delete("t", "g", "n"), set(1, "t", "g", "n") }, { "[t] g = { a = 1, n = 1 }" } },
		}
		for _, case in ipairs(cases) do
			helpers.it("plans: " .. case[1], function()
				helpers.assert_eq((planned(case[2], case[3])), case[4], case[1])
			end)
		end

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
				local ok, detail, candidate = Writer.prepare_batch("/virtual/leaf_rows_edges.toml",
					LeafRows.prepare(source, { set(2, "t", key), delete("t", key) }),
					{ read_with_status = function() return source, "ok" end })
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
				local ok, detail, candidate = Writer.prepare_batch("/virtual/leaf_rows_edges.toml", rows,
					{ read_with_status = function() return case[1], "ok" end })
				helpers.assert_eq(ok, false, "a key cannot be both a value and a table")
				helpers.assert_eq(detail, "the batch cannot address the destination without ambiguous TOML keys")
				helpers.assert_nil(candidate, "a refusal offers no bytes")
			end
		end)

		helpers.it("publishes a leaf that is not a number", function()
			local source, nan = "[t]\nv = 1\nk = 1e2\n", 0 / 0
			helpers.assert_eq(written(source, { set(nan, "t", "v") }), "[t]\nv = nan\nk = 1e2\n", "a replaced leaf")
			helpers.assert_eq(written(source, { set(nan, "t", "n") }), "[t]\nn = nan\nv = 1\nk = 1e2\n", "a new leaf")
			for _, case in ipairs({ { nan, 1 }, { 1, nan }, { nan, nil } }) do
				local row = LeafRows.prepare(source, { set(case[1], "t", "v") })[1]
				row.value = case[2]
				refuses("TOML source-shape row ownership changed", "a value changed to or from NaN",
					LeafRows.publication_literal, row, source)
			end
		end)

		helpers.it("changes only the planned bytes of the file", function()
			helpers.assert_eq(written(BOM .. "[t]\r\ng = { f = 1.0, e = [], m = {} }\r\nk = 0x1F # hex\r\n",
				{ set(2, "t", "g", "x:y") }),
				BOM .. "[t]\r\ng = { e = [], f = 1.0, m = {  }, \"x:y\" = 2 }\r\nk = 0x1F # hex\r\n",
				"the mark, the line ends, the kinds and the neighbour stay")
			helpers.assert_eq(written(BOM .. "[t]\ng = { a = 1 }\nk = 1e2\n", { delete("t", "g", "a") }),
				BOM .. "[t]\nk = 1e2\n", "the emptied container leaves no line")
		end)
	end)
end

return M
