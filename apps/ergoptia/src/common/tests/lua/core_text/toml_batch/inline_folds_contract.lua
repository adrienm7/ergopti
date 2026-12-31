--- common/tests/lua/core_text/toml_batch/inline_folds_contract.lua

--- ==============================================================================
--- MODULE: TOML Inline Folds Contract
--- DESCRIPTION:
--- A saved preference may live inside an inline table the user wrote by hand,
--- next to entries the driver does not know. A change the writer cannot make in
--- place becomes one replacement of that table, with every other entry kept; any
--- other change goes through as it is.
--- ==============================================================================

local M = {}

local SETTINGS = table.concat({
	"[llm]", "plain = 1", "group = { a = 1, sub = { x = 1, y = 2 } }", "list = [1, 2]",
	"[llm.deep]", "only = { z = 1 }", '"x y" = { a = 1 }',
	"nest = { b = 1, hollow = {}, one = { two = { x = 1 } } }", "[llmore]", "near = { a = 1 }", "[other]", "group = { a = 9 }", "",
}, "\n")
local HOTSTRINGS = table.concat({
	"[hotstrings]", '"ext:p:b" = { x = true }', "[hotstrings.groups]", '"a.b" = { k = 1, "q.r" = { z = 1 } }', "",
}, "\n")

local function set(section, key, value) return { section = section, key = key, value = value } end
local function drop(section, key) return { section = section, key = key, delete = true } end

-- What each batch leaves to the writer (by index) and the tables it replaces.
local LLM_CASES = {
	{ "a scalar the writer can edit in place", { set("llm.group", "a", 2) }, { 1 }, {} },
	{ "a setting outside any inline table", { set("llm", "plain", 2) }, { 1 }, {} },
	{ "a setting of a group the file does not hold", { set("llm.new.group", "a", { 1 }) }, { 1 }, {} },
	{ "a list, which is no table of settings", { set("llm.list", "a", { 1 }) }, { 1 }, {} },
	{ "a table of another root", { set("other.group", "a", { 1 }), set("llmore.near", "a", { 1 }) }, { 1, 2 }, {} },
	{ "a value that is a list", { set("llm.group", "a", { 5 }) }, {},
		{ { path = { "llm", "group" }, value = { a = { 5 }, sub = { x = 1, y = 2 } } } } },
	{ "a leaf below tables that do not exist yet", { set("llm.group.n1.n2", "v", 5) }, {},
		{ { path = { "llm", "group" }, value = { a = 1, sub = { x = 1, y = 2 }, n1 = { n2 = { v = 5 } } } } } },
	{ "a leaf of a table that exists below", { set("llm.group.sub", "x", { 5 }) }, {},
		{ { path = { "llm", "group" }, value = { a = 1, sub = { x = { 5 }, y = 2 } } } } },
	{ "a removal beside another change", { drop("llm.group.sub", "x"), set("llm.group", "a", { 5 }) }, {},
		{ { path = { "llm", "group" }, value = { a = { 5 }, sub = { y = 2 } } } } },
	{ "a removal that empties the table inside", { drop("llm.group.sub", "x"), drop("llm.group.sub", "y"),
		set("llm.group", "a", { 5 }) }, {}, { { path = { "llm", "group" }, value = { a = { 5 } } } } },
	{ "a removal of what is not there", { drop("llm.group.no.no", "z"), set("llm.group", "a", { 5 }) }, {},
		{ { path = { "llm", "group" }, value = { a = { 5 }, sub = { x = 1, y = 2 } } } } },
	{ "a removal that empties two tables, one in the other", { drop("llm.deep.nest.one.two", "x"),
		set("llm.deep.nest", "b", { 2 }) }, {}, { { path = { "llm", "deep", "nest" }, value = { b = { 2 }, hollow = {} } } } },
	{ "a removal below a table that is already empty", { drop("llm.deep.nest.hollow.no", "z"), set("llm.deep.nest", "b", { 2 }) }, {},
		{ { path = { "llm", "deep", "nest" }, value = { b = { 2 }, hollow = {}, one = { two = { x = 1 } } } } } },
	{ "a name no bare key could spell", { set("llm.group", "e f", { 5 }) }, {},
		{ { path = { "llm", "group" }, value = { a = 1, sub = { x = 1, y = 2 }, ["e f"] = { 5 } } } } },
	{ "a quoted name with two dots in a row", { set('llm.group."x..y"', "k", 5) }, {},
		{ { path = { "llm", "group" }, value = { a = 1, sub = { x = 1, y = 2 }, ["x..y"] = { k = 5 } } } } },
	{ "a table of a quoted name", { set('llm.deep."x y"', "a", { 5 }) }, {},
		{ { path = { "llm", "deep", "x y" }, value = { a = { 5 } } } } },
	{ "changes on both sides, in their order", { set("llm", "plain", 2), set("llm.group", "a", { 5 }), set("llm", "more", 3) },
		{ 1, 3 }, { { path = { "llm", "group" }, value = { a = { 5 }, sub = { x = 1, y = 2 } } } } },
	{ "two tables", { set("llm.group", "a", { 5 }), set("llm.deep.only", "z", { 6 }) }, {},
		{ { path = { "llm", "deep", "only" }, value = { z = { 6 } } },
			{ path = { "llm", "group" }, value = { a = { 5 }, sub = { x = 1, y = 2 } } } } },
}

-- Names of a hotstring table may hold a dot or a colon: they are quoted keys.
local HOTSTRING_CASES = {
	{ "a new entry of a quoted name", { set('hotstrings."ext:p:b"', "y", true) }, {},
		{ { path = { "hotstrings", "ext:p:b" }, value = { x = true, y = true } } } },
	{ "an entry below two quoted names", { set('hotstrings.groups."a.b"."q.r"', "y", { 1 }) }, {},
		{ { path = { "hotstrings", "groups", "a.b" }, value = { k = 1, ["q.r"] = { z = 1, y = { 1 } } } } } },
	{ "a removal that empties the table inside", { drop('hotstrings.groups."a.b"."q.r"', "z") }, {},
		{ { path = { "hotstrings", "groups", "a.b" }, value = { k = 1 } } } },
	{ "a removal of the last entry removes the name", { drop('hotstrings."ext:p:b"', "x") }, {},
		{ { path = { "hotstrings", "ext:p:b" }, delete = true } } },
	{ "a name its owner spells without quotes", { set("hotstrings.ext:p:b", "y", { 1 }) }, {},
		{ { path = { "hotstrings", "ext:p:b" }, value = { x = true, y = { 1 } } } } },
	{ "a table below a name its owner spells without quotes", { set("hotstrings.ext:p:b.sub", "y", 1) }, {},
		{ { path = { "hotstrings", "ext:p:b" }, value = { x = true, sub = { y = 1 } } } } },
	{ "a name the file does not hold", { set("hotstrings.groups", "other", 1) }, { 1 }, {} },
	{ "a root of its own", { set("hotstrings", "plain", 1) }, { 1 }, {} },
}

-- Two headers whose names differ by the quotes the second one holds.
local QUOTED = table.concat({ '[llm."x y"]', "g = { a = 1 }", "[llm.'\"x y\"']", "g = { a = 2 }", "" }, "\n")
local QUOTED_CASES = {
	{ "a table under a quoted header", { set('llm."x y".g', "b", { 5 }) }, {},
		{ { path = { "llm", "x y", "g" }, value = { a = 1, b = { 5 } } } } },
	{ "a table under a header whose name holds the quotes", { set('llm."\\"x y\\"".g', "b", { 5 }) }, {},
		{ { path = { "llm", '"x y"', "g" }, value = { a = 2, b = { 5 } } } } },
}

--- The operations in the order of their paths: the module gives them in any order.
local function sorted(operations)
	table.sort(operations, function(left, right) return table.concat(left.path, ".") < table.concat(right.path, ".") end)
	return operations
end

local function register_cases(helpers, Inline, root, content, cases)
	helpers.describe("inline folds under " .. root, function()
		for _, case in ipairs(cases) do
			helpers.it("handles " .. case[1], function()
				local untouched, operations = Inline.fold(content, case[2], root)
				local wanted = {}
				for position, index in ipairs(case[3]) do wanted[position] = case[2][index] end
				helpers.assert_eq(untouched, wanted)
				helpers.assert_eq(sorted(operations), case[4])
			end)
		end
	end)
end

local function register_owner(helpers, Inline)
	helpers.describe("inline folds and their owner", function()
		helpers.it("drops the rows the owner disclaims, named by their path", function()
			local asked = {}
			local rows = { set("llm", "plain", 3), set("llm.group", "a", { 5 }), set("llm.group", "b", { 6 }) }
			local untouched, operations = Inline.fold(SETTINGS, rows, "llm", function(path, row)
				asked[#asked + 1] = { path, row.key }
				return path ~= "llm.group.a"
			end)
			helpers.assert_eq(asked, { { "llm.plain", "plain" }, { "llm.group.a", "a" }, { "llm.group.b", "b" } })
			helpers.assert_eq({ untouched, operations },
				{ {}, { { path = { "llm", "group" }, value = { a = { 5 }, sub = { x = 1, y = 2 } } } } })
		end)

		helpers.it("names a key of no section by itself", function()
			for _, root in ipairs({ "llm", "hotstrings" }) do
				local named
				Inline.fold("", { set("", "key", 1) }, root, function(path) named = path end)
				helpers.assert_eq(named, "key", root)
			end
		end)

		helpers.it("removes what a removal names, even when its owner notes a value on the row", function()
			local _, operations = Inline.fold(SETTINGS, { drop("llm.deep.nest", "one") }, "llm", function(_, row) row.value = 7 end)
			helpers.assert_eq(operations, { { path = { "llm", "deep", "nest" }, value = { b = 1, hollow = {} } } })
		end)

		helpers.it("changes neither the rows nor the values it was given", function()
			local value = { 5 }
			local _, operations = Inline.fold(SETTINGS, { set("llm.group", "a", value) }, "llm")
			operations[1].value.a[1] = 7
			helpers.assert_eq(value, { 5 })
		end)
	end)

	helpers.describe("inline folds that refuse", function()
		local function refusal(content, rows, root)
			local ok, err = pcall(Inline.fold, content, rows, root)
			helpers.assert_eq(ok, false)
			return tostring(err)
		end

		helpers.it("a leaf below a plain value", function()
			helpers.assert_contains(refusal(SETTINGS, { set("llm.group.a", "b", 1) }, "llm"),
				"inline preference ownership crosses a scalar")
		end)

		helpers.it("a file whose value never closes, with the reason", function()
			local _, detail = require("core.text.engine.toml_codec.record_scanner").scan_records("a = [", {})
			helpers.assert_eq(type(detail), "string")
			helpers.assert_contains(refusal("a = [", { set("llm", "a", 1) }, "llm"), detail)
		end)

		helpers.it("two rows for one place, with the writer's reason", function()
			helpers.assert_contains(refusal(SETTINGS, { set("llm", "plain", 1), set("llm", "plain", 2) }, "llm"),
				"duplicate inline row identity")
		end)

		helpers.it("a path that is none", function()
			for _, root in ipairs({ "llm", "hotstrings" }) do
				helpers.assert_contains(refusal("", { set(root .. '."open', "a", 1) }, root), "invalid semantic preference path")
			end
		end)
	end)
end

function M.register(helpers)
	local Inline = require("core.text.engine.toml_codec.inline_updates")
	register_cases(helpers, Inline, "llm", SETTINGS, LLM_CASES)
	register_cases(helpers, Inline, "llm", QUOTED, QUOTED_CASES)
	register_cases(helpers, Inline, "hotstrings", HOTSTRINGS, HOTSTRING_CASES)
	register_owner(helpers, Inline)
end

return M
