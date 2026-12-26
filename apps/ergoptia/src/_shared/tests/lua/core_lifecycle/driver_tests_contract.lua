--- _shared/tests/lua/core_lifecycle/driver_tests_contract.lua

--- ==============================================================================
--- MODULE: Driver Tests Kept Beside Their Module Contract
--- DESCRIPTION:
--- Pins tests.lua.core_lifecycle.driver_tests on a repository of its own: a test a module
--- keeps loads in place under its driver name, another driver's is left alone,
--- and a test held in both places is refused.
--- ==============================================================================

local M = {}

local Native = require("luv")
local PACKAGES = "/packages"

local DriverTests = require("tests.lua.core_lifecycle.driver_tests")
local Isolation = require("tests.lua.core_lifecycle.module_isolation")

--- Creates a folder and its parents below an existing root.
--- @param root string Existing folder.
--- @param relative string Path below it.
local function make_folder(root, relative)
	local path = root
	for part in relative:gmatch("[^/]+") do
		path = path .. "/" .. part
		if not Native.fs_stat(path) then assert(Native.fs_mkdir(path, 448)) end
	end
end

--- Writes one test file that returns a value.
--- @param root string Repository root.
--- @param folder string Folder below it.
--- @param name string File name.
local function write_test(root, folder, name)
	make_folder(root, folder)
	local handle = assert(io.open(root .. "/" .. folder .. "/" .. name, "wb"))
	assert(handle:write("return 'in place'\n"))
	assert(handle:close())
end

--- Runs a case in a repository with one kept test, then restores the loader.
--- @param case function Receives the repository and the driver root.
local function with_repository(case)
	local searchers = package.searchers or package.loaders
	local before = #searchers
	local root = assert(Native.fs_mkdtemp((Native.os_tmpdir():gsub("\\", "/")) .. "/package-tests-XXXXXX"))
	local driver = "apps/product/src/driver"
	make_folder(root, driver)
	make_folder(root, PACKAGES)
	write_test(root .. PACKAGES, "group/two-words/tests/driver/unit/engine", "test_a.lua")
	write_test(root .. PACKAGES, "group/two-words/tests/other/unit", "test_b.lua")
	local ok, failure = pcall(case, root, root .. "/" .. driver)
	if #searchers > before then table.remove(searchers) end
	assert(ok, failure)
end

--- Runs the contract with one driver's helpers.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	helpers.describe("driver tests kept beside their module", function()
		helpers.it("(driver-tests) loads this driver's in place under their driver name", function()
			with_repository(function(root, driver_root)
				local name = "tests.unit.two_words.engine.test_a"
				DriverTests.install(driver_root)
				helpers.assert_eq(DriverTests.kept_names(driver_root), { name })
				helpers.assert_eq(DriverTests.path(driver_root, name),
					root .. "/packages/group/two-words/tests/driver/unit/engine/test_a.lua")
				local ok, value = pcall(require, name)
				package.loaded[name] = nil
				helpers.assert_true(ok, tostring(value))
				helpers.assert_eq(value, "in place")
			end)
		end)
		helpers.it("(driver-tests) starts one again for each test file, like a helper of the driver", function()
			with_repository(function(root, driver_root)
				local name = "tests.unit.two_words.engine.test_a"
				DriverTests.install(driver_root)
				local drop = Isolation.capture_test_library(driver_root, root)
				require(name)
				drop()
				local left = package.loaded[name]
				package.loaded[name] = nil
				helpers.assert_nil(left, "what one file left there reached the next one")
			end)
		end)
		helpers.it("(driver-tests) refuses a test held in both places", function()
			with_repository(function(root, driver_root)
				write_test(root, "apps/product/src/driver/tests/unit/two_words/engine", "test_a.lua")
				local ok, failure = pcall(DriverTests.install, driver_root)
				helpers.assert_eq(ok, false, "one file would hide the other")
				helpers.assert_true(tostring(failure):find("test_a", 1, true) ~= nil, tostring(failure))
			end)
		end)
	end)
end

return M
