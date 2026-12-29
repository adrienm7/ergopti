--- _shared/tests/lua/core/runner_files_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Runner Test-File Selection Contract
--- DESCRIPTION:
--- Pins tests.lua.core.runner_files, the --files selection both Lua runners use
--- for the tests of a change: listed modules in inventory order, path spellings
--- normalized, and a listed file the runner did not discover refused. Pins too
--- the orders --shuffle draws: of the modules, and of the keys of a table.
--- ==============================================================================

local M = {}

--- Writes a temporary --files list.
--- @param text string List content.
--- @return string path Temporary file path.
local function write_list(text)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
	return path
end

--- Runs the contract with one driver's helpers.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	local RunnerFiles = require("tests.lua.core.runner_files")
	local inventory = {
		"tests.meta.corpus.test_corpus_tap_hold",
		"tests.unit.keyboard.test_a",
		"tests.unit.menu.test_b",
	}
	helpers.describe("Lua runner --files selection", function()
		helpers.it("(runner-files) keeps the listed modules in inventory order", function()
			local list = write_list("\239\187\191tests/unit/menu/test_b.lua\r\n./tests\\meta\\corpus\\test_corpus_tap_hold.lua\n\n")
			local ok, selected = pcall(RunnerFiles.select, inventory, list)
			os.remove(list)
			helpers.assert_true(ok, tostring(selected))
			helpers.assert_eq(selected, { "tests.meta.corpus.test_corpus_tap_hold", "tests.unit.menu.test_b" })
		end)
		helpers.it("(runner-files) refuses a listed file the runner did not discover", function()
			local list = write_list("tests/unit/menu/test_b.lua\ntests/unit/menu/test_moved.lua\n")
			local ok, failure = pcall(RunnerFiles.select, inventory, list)
			os.remove(list)
			helpers.assert_eq(ok, false, "a moved test must fail the run")
			helpers.assert_true(tostring(failure):find("test_moved", 1, true) ~= nil, tostring(failure))
		end)
		helpers.it("(runner-files) refuses an empty list", function()
			local list = write_list("\n\n")
			local ok = pcall(RunnerFiles.select, inventory, list)
			os.remove(list)
			helpers.assert_eq(ok, false, "an empty list must not run zero tests")
		end)
		helpers.it("(runner-key-order) a seed gives the keys of a table one order, and another seed another", function()
			local KeyOrder = require("tests.lua.core.key_order")
			local actions = { change = 1, reset = 2, read = 3, close = 4, "first", [2.5] = "between", [true] = "flag" }
			local function walk(seed)
				local seen = {}
				for key, value in KeyOrder.pairs_for(seed)(actions) do
					helpers.assert_true(actions[key] == value, tostring(key))
					if type(key) == "string" then seen[#seen + 1] = key else helpers.assert_eq(#seen, 0, "a text comes last") end
				end
				return table.concat(seen, " ")
			end
			local orders, count = {}, 0
			for seed = 1, 50 do
				local order = walk(tostring(seed))
				helpers.assert_eq(walk(tostring(seed)), order, "a seed replays its order")
				helpers.assert_eq(select(2, order:gsub("%S+", "")), 4, "every key once")
				if not orders[order] then orders[order], count = true, count + 1 end
			end
			helpers.assert_true(count > 12, "fifty seeds try most of the 24 orders: " .. count)
		end)
		helpers.it("(runner-key-order) a key removed by the walk is not given", function()
			local KeyOrder = require("tests.lua.core.key_order")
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
			local KeyOrder = require("tests.lua.core.key_order")
			local compile = loadstring or load
			local text = "local pairs, actions = ...; local step = pairs(actions); return step"
			local function step_of(file) return assert(compile(text, file))(KeyOrder.pairs_for("3"), { a = 1, b = 2 }) end
			helpers.assert_true(step_of("@src/core/events.lua") == next)
			helpers.assert_true(step_of("@tests/unit/test_events.lua") ~= next)
			helpers.assert_true(step_of("@/home/x/packages/services/tests/linux/test_events.lua") ~= next)
		end)
		helpers.it("(runner-key-order) refuses a seed that is no whole number", function()
			local KeyOrder = require("tests.lua.core.key_order")
			for _, seed in ipairs({ "0", "-1", "1.5", "x", "2147483647" }) do
				helpers.assert_eq(pcall(KeyOrder.pairs_for, seed), false, seed)
			end
		end)
		helpers.it("(runner-shuffle) one seed gives one order, of the same modules", function()
			local names = { "a", "b", "c", "d", "e" }
			-- The AutoHotkey runner pins the same order for the same seed.
			helpers.assert_eq(RunnerFiles.shuffle(names, "7"), { "c", "b", "a", "d", "e" })
			helpers.assert_eq(names, { "a", "b", "c", "d", "e" }, "the inventory keeps its order")
			local sorted = RunnerFiles.shuffle(names, "8")
			table.sort(sorted)
			helpers.assert_eq(sorted, names, "no module is lost or run twice")
		end)
		helpers.it("(runner-shuffle) refuses a seed it could not replay", function()
			for _, seed in ipairs({ "", "0", "-3", "1.5", "x", "2147483647" }) do
				helpers.assert_eq(pcall(RunnerFiles.shuffle, { "a" }, seed), false, "seed " .. seed)
			end
		end)
	end)
end

return M
