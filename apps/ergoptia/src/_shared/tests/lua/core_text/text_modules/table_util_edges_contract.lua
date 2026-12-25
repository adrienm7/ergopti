--- _shared/tests/lua/core_text/text_modules/table_util_edges_contract.lua

--- ==============================================================================
--- MODULE: Table Utilities Edge Contract
--- DESCRIPTION:
--- Pins what table_util_contract.lua leaves open in
--- _shared/core/text/engine/table_util.lua: counting by predicate, the two
--- structural comparisons, the text ordering and the exact refusals a caller
--- receives, on both Lua runners.
--- ==============================================================================

local M = {}

local TABLE_UTIL = "core.text.engine.table_util"

--- Asserts that call raises message and that the position names the line of
--- this file where the helper was called, not a line inside the module.
--- @param helpers table Driver test API.
--- @param call function One-line closure calling the helper.
--- @param message string Exact refusal text after the position.
local function refused_at_caller(helpers, call, message)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false, "the call is refused")
	local line, text = tostring(failure):match("table_util_edges_contract%.lua:(%d+): (.*)$")
	helpers.assert_eq(text, message, "the refusal names the helper and what it got")
	helpers.assert_eq(tonumber(line), debug.getinfo(call, "S").linedefined, "the refusal points at the caller")
end

--- Registers counting by predicate, the copies and their refusals.
--- @param helpers table Driver test API.
local function register_copies(helpers)
	local TableUtil = require(TABLE_UTIL)

	helpers.describe("table_util edges: predicates, comparisons and refusals", function()
		helpers.it("(table-util-edges) count_where counts every entry the predicate accepts", function()
			local source = { 1, 2, 3, 4, name = 5 }
			helpers.assert_eq(TableUtil.count_where(source, function(value) return value > 2 end), 3)
			helpers.assert_eq(TableUtil.count_where(source, function(_, key) return type(key) == "number" end), 4)
			helpers.assert_eq(TableUtil.count_where(source, function() return 0 end), 5, "0 is truthy")
			helpers.assert_eq(TableUtil.count_where(source, function() return nil end), 0)
			helpers.assert_eq(TableUtil.count_where(source, function() return false end), 0)
			helpers.assert_eq(TableUtil.count_where({}, function() return true end), 0)
		end)

		helpers.it("(table-util-edges) a wrong argument is refused by name at the caller", function()
			local yes = function() return true end
			refused_at_caller(helpers, function() local _ = TableUtil.shallow_copy(5) end,
				"table_util.shallow_copy expects a table, got number")
			refused_at_caller(helpers, function() local _ = TableUtil.sorted_keys("x") end,
				"table_util.sorted_keys expects a table, got string")
			refused_at_caller(helpers, function() local _ = TableUtil.count(true) end,
				"table_util.count expects a table, got boolean")
			refused_at_caller(helpers, function() local _ = TableUtil.count_where(nil, yes) end,
				"table_util.count_where expects a table, got nil")
			refused_at_caller(helpers, function() local _ = TableUtil.sorted_keys({}, "numeric") end,
				"table_util.sorted_keys expects a comparison function, got string")
			refused_at_caller(helpers, function() local _ = TableUtil.count_where({}, 7) end,
				"table_util.count_where expects a predicate function, got number")
			refused_at_caller(helpers, function() local _ = TableUtil.count_where({}) end,
				"table_util.count_where expects a predicate function, got nil")
		end)

		helpers.it("(table-util-edges) a cyclic copy is refused with its own message", function()
			local cyclic = {}
			cyclic.self = cyclic
			for _, copy in ipairs({ TableUtil.deep_copy, TableUtil.deep_copy_with_keys }) do
				local ok, failure = pcall(copy, cyclic)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(failure, "table_util: deep copy of a cyclic table")
			end
		end)

		helpers.it("(table-util-edges) a deep copy drops metatables and passes functions through", function()
			local nested = setmetatable({ 1 }, {})
			local copy = TableUtil.deep_copy(setmetatable({ nested }, {}))
			helpers.assert_nil(getmetatable(copy))
			helpers.assert_nil(getmetatable(copy[1]))
			local action = function() end
			helpers.assert_true(TableUtil.deep_copy(action) == action)
			helpers.assert_true(TableUtil.deep_copy_with_keys(action) == action)
		end)
	end)
end

--- Registers what a copy and a count hold.
--- @param helpers table Driver test API.
local function register_contents(helpers)
	local TableUtil = require(TABLE_UTIL)

	helpers.describe("table_util edges: what a copy and a count hold", function()
		helpers.it("(table-util-edges) shallow_copy holds the same entries in a new table", function()
			local child = {}
			local source = { "a", child = child, flag = false }
			local copy = TableUtil.shallow_copy(source)
			helpers.assert_true(copy ~= source)
			helpers.assert_eq(copy, source)
			helpers.assert_true(copy.child == child, "nested tables are shared")
		end)

		helpers.it("(table-util-edges) deep_copy keeps key tables, deep_copy_with_keys copies them", function()
			local key = { "key" }
			local source = { [key] = 1 }
			helpers.assert_eq(TableUtil.deep_copy(source)[key], 1, "the same key object")
			local copied = TableUtil.deep_copy_with_keys(source)
			helpers.assert_nil(copied[key], "another key object")
			local other = next(copied)
			helpers.assert_eq(other, { "key" })
			helpers.assert_eq(copied[other], 1)
		end)

		helpers.it("(table-util-edges) a table reached twice without a cycle is copied twice", function()
			local shared = { 1 }
			for _, copy in ipairs({ TableUtil.deep_copy, TableUtil.deep_copy_with_keys }) do
				local result = copy({ a = shared, b = shared })
				helpers.assert_eq(result.a, shared)
				helpers.assert_eq(result.b, shared)
				helpers.assert_true(result.a ~= result.b)
			end
		end)

		helpers.it("(table-util-edges) count counts array and hash entries", function()
			helpers.assert_eq(TableUtil.count({}), 0)
			helpers.assert_eq(TableUtil.count({ "a", "b", name = false }), 3)
		end)
	end)
end

--- Registers the ordering and the structural comparisons.
--- @param helpers table Driver test API.
local function register_comparisons(helpers)
	local TableUtil = require(TABLE_UTIL)

	helpers.describe("table_util edges: ordering and equality", function()
		helpers.it("(table-util-edges) sorted_keys follows the caller's comparison", function()
			local source = { [1] = true, [2] = true, [3] = true }
			helpers.assert_eq(TableUtil.sorted_keys(source, function(a, b) return a > b end), { 3, 2, 1 })
		end)

		helpers.it("(table-util-edges) by_text compares the printed forms strictly", function()
			helpers.assert_eq(TableUtil.by_text(10, 9), true)
			helpers.assert_eq(TableUtil.by_text(9, 10), false)
			helpers.assert_eq(TableUtil.by_text(4, 4), false, "a key never sorts before itself")
		end)

		helpers.it("(table-util-edges) deep_equal compares types, values and both key sets", function()
			local cases = {
				{ 1, 1, true }, { "a", "a", true }, { false, false, true }, { nil, nil, true },
				{ 1, 2, false }, { 1, "1", false }, { nil, false, false }, { {}, 1, false }, { 1, {}, false },
				{ {}, {}, true }, { { 1, { a = 2 } }, { 1, { a = 2 } }, true },
				{ { 1, { a = 2 } }, { 1, { a = 3 } }, false },
				{ { a = 1 }, {}, false }, { {}, { a = 1 }, false },
				{ { a = 1 }, { a = 1, b = 2 }, false },
				{ {}, { a = false }, false }, { { a = false }, { a = false }, true },
				{ { {} }, { 1 }, false },
			}
			for index, case in ipairs(cases) do
				helpers.assert_eq(TableUtil.deep_equal(case[1], case[2]), case[3], "deep_equal case " .. index)
			end
			local tagged = setmetatable({ 1 }, { __index = { extra = 2 } })
			helpers.assert_eq(TableUtil.deep_equal(tagged, { 1 }), true, "metatables are not compared")
		end)

		helpers.it("(table-util-edges) shallow_equal compares one level of two tables", function()
			local child = {}
			local cases = {
				{ {}, {}, true }, { { 1, a = child }, { 1, a = child }, true },
				{ { a = {} }, { a = {} }, false }, { { a = 1 }, { a = 2 }, false },
				{ { a = 1 }, {}, false }, { {}, { a = 1 }, false },
				{ { a = false }, {}, false }, { {}, { a = false }, false },
				{ 1, 1, false }, { "a", "a", false }, { nil, nil, false }, { {}, nil, false }, { nil, {}, false },
				{ {}, "a", false }, { "a", {}, false },
			}
			for index, case in ipairs(cases) do
				helpers.assert_eq(TableUtil.shallow_equal(case[1], case[2]), case[3], "shallow_equal case " .. index)
			end
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_copies(helpers)
	register_contents(helpers)
	register_comparisons(helpers)
end

return M
