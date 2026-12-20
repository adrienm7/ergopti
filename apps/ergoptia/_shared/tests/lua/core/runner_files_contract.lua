--- _shared/tests/lua/core/runner_files_contract.lua

--- ==============================================================================
--- MODULE: Shared Lua Runner Test-File Selection Contract
--- DESCRIPTION:
--- Pins tests.lua.core.runner_files, the --files selection both Lua runners use
--- for the tests of a change: listed modules in inventory order, path spellings
--- normalised, and a listed file the runner did not discover refused.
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
	end)
end

return M
