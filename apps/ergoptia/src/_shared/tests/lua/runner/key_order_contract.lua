--- _shared/tests/lua/runner/key_order_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Key Order Contract
--- DESCRIPTION:
--- Pins tests.lua.runner.key_order, the order --shuffle gives the text keys of a
--- table a test walks with pairs: one seed replays it, another seed changes it, and
--- the walks of the product stay Lua's own.
--- ==============================================================================

local M = {}

local KeyOrder = require("tests.lua.runner.key_order")

--- Walks a table of text and other keys as a test does under one seed.
--- @param helpers table The driver's test helpers.
--- @param seed string The seed.
--- @return string order The text keys, in the order given.
local function walk(helpers, seed)
	local actions = { change = 1, reset = 2, read = 3, close = 4, "first", [2.5] = "between", [true] = "flag" }
	local seen = {}
	for key, value in KeyOrder.pairs_for(seed)(actions) do
		helpers.assert_true(actions[key] == value, tostring(key))
		if type(key) == "string" then seen[#seen + 1] = key else helpers.assert_eq(#seen, 0, "a text comes last") end
	end
	return table.concat(seen, " ")
end

--- Runs the contract with one driver's helpers.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	helpers.it("(runner-key-order) a seed gives the keys of a table one order, and another seed another", function()
		local orders, count = {}, 0
		for seed = 1, 50 do
			local order = walk(helpers, tostring(seed))
			helpers.assert_eq(walk(helpers, tostring(seed)), order, "a seed replays its order")
			helpers.assert_eq(select(2, order:gsub("%S+", "")), 4, "every key once")
			if not orders[order] then orders[order], count = true, count + 1 end
		end
		helpers.assert_true(count > 12, "fifty seeds try most of the 24 orders: " .. count)
	end)
	helpers.it("(runner-key-order) a key removed by the walk is not given", function()
		local left, seen = { a = 1, b = 2, c = 3 }, 0
		for key in KeyOrder.pairs_for("3")(left) do
			seen = seen + 1
			for other in next, left do
				if other ~= key then left[other] = nil end
			end
		end
		helpers.assert_eq(seen, 1)
	end)
	helpers.it("(runner-key-order) the walks of the product stay Lua's own", function()
		local compile = loadstring or load
		local text = "local pairs, actions = ...; local step = pairs(actions); return step"
		local function step_of(file) return assert(compile(text, file))(KeyOrder.pairs_for("3"), { a = 1, b = 2 }) end
		helpers.assert_true(step_of("@src/core/events.lua") == next)
		helpers.assert_true(step_of("@tests/unit/test_events.lua") ~= next)
		helpers.assert_true(step_of("@/home/x/packages/services/tests/linux/test_events.lua") ~= next)
	end)
	helpers.it("(runner-key-order) a walk calls nothing a test may count", function()
		local original, calls = string.find, 0
		string.find = function(...) calls = calls + 1; return original(...) end
		local ok, failure = pcall(walk, helpers, "3")
		string.find = original
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(calls, 0)
	end)
	helpers.it("(runner-key-order) refuses a seed that is no whole number", function()
		for _, seed in ipairs({ "0", "-1", "1.5", "x", "2147483647" }) do
			helpers.assert_eq(pcall(KeyOrder.pairs_for, seed), false, seed)
		end
	end)
end

return M
