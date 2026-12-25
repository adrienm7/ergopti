--- _shared/tests/lua/core_text/toml_leaf_rows/planning_contract.lua

--- ==============================================================================
--- MODULE: TOML Leaf Rows Planning Contract
--- DESCRIPTION:
--- Pins the rows leaf_rows.lua plans for leaf operations: which are ordinary
--- rows, which rewrite one inline container, and what an empty one becomes.
--- ==============================================================================

local M = {}

local Support = require("tests.lua.core_text.toml_leaf_rows.leaf_rows_support")

local set, delete = Support.set, Support.delete

-- Each case: what is promised, source bytes, operations, planned rows.
local ROWS_AND_CONTAINERS = {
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
}

local INLINE_AND_HEADERS = {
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
	{ "nor does U+0000, which a quoted name may hold too", '["t\\u0000a"]\nb = { x = 1 }\n',
		{ set(2, "t", "a", "b", "x"), set(1, "t", "a\0b", "x y"), set(3, "t", "a", "b", "c") },
		{ "[t.a.b] x = 2", "[t.a.b] c = 3", '[t] a\0b = { "x y" = 1 }' } },
	{ "nor do the digits of a name, which may look like a length", "",
		{ set(1, "t", "1a8bbbbbbbb", "x y"), set(2, "t", "1", "a", "bbbbbbbb", "c") },
		{ "[t.1.a.bbbbbbbb] c = 2", '[t] 1a8bbbbbbbb = { "x y" = 1 }' } },
	{ "an assignment before any header is no inline container", "g = { x = 1 }\n[t]\nh = { x = 1 }\n",
		{ set(2, "g", "x"), set(2, "t", "h", "x") }, { "[g] x = 2", "[t] h = { x = 2 }" } },
	{ "an inline table under another header is not this one", "[u]\ng = { x = 1 }\n",
		{ set(2, "t", "g", "x") }, { "[t.g] x = 2" } },
	{ "a dotted assignment to a scalar is an ordinary row", "[t]\ng.a = 1\n",
		{ set(2, "t", "g", "a") }, { "[t.g] a = 2" } },
}

local DELETIONS = {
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

--- Pins the exact rows of every planning case.
--- @param helpers table Driver test helpers.
--- @param tools table Builders of leaf_rows_support.
local function register_plans(helpers, tools)
	local planned = tools.planned

	for _, cases in ipairs({ ROWS_AND_CONTAINERS, INLINE_AND_HEADERS, DELETIONS }) do
		for _, case in ipairs(cases) do
			helpers.it("plans: " .. case[1], function()
				helpers.assert_eq((planned(case[2], case[3])), case[4], case[1])
			end)
		end
	end
end

--- Registers the contract.
--- @param helpers table Driver test helpers.
function M.register(helpers)
	local tools = Support.new(helpers)
	helpers.describe("toml leaf rows edges: planning", function()
		register_plans(helpers, tools)
	end)
end

return M
