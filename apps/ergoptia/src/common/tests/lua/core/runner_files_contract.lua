--- common/tests/lua/core/runner_files_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Runner Test-File Selection Contract
--- DESCRIPTION:
--- Pins tests.lua.core.runner_files, the --files selection both Lua runners use
--- for the tests of a change: listed modules in inventory order, path spellings
--- normalized, and a listed file the runner did not discover refused. Pins too
--- the order --shuffle draws; key_order_contract.lua pins the one of the keys.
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
		helpers.it("(runner-files) marks where a module begins by asking for a file that is not there", function()
			local genuine, asked = io.open, {}
			io.open = function(path, mode)
				asked[#asked + 1] = { path, mode }
				return genuine(path, mode)
			end
			local ok, failure = pcall(RunnerFiles.begin, "tests.unit.menu.test_b")
			io.open = function() return {} end
			local accepted = pcall(RunnerFiles.begin, "tests.unit.menu.test_b")
			io.open = genuine
			helpers.assert_true(ok, tostring(failure))
			helpers.assert_eq(asked, { { "/optitest/mark/tests.unit.menu.test_b", "rb" } })
			helpers.assert_eq(accepted, false, "a mark that is a file would mark nothing")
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
