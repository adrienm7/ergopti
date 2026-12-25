--- _shared/tests/lua/core_lifecycle/driver_tests.lua

--- ==============================================================================
--- MODULE: Test Files Of A Driver
--- DESCRIPTION:
--- The one place where a test that scans the suite learns where the driver's unit
--- and meta tests are, the Lua twin of driver-files.cjs in the tools.
---
--- FEATURES & RATIONALE:
--- 1. A test may later sit beside the module it covers. A scan that lists the
---    folders itself would then stay green while it no longer reads it.
--- ==============================================================================

local M = {}

local Discovery = require("tests.lua.core.runner_discovery")

local ROOTS = { "tests/meta", "tests/unit" }

--- The file of one test module.
--- @param driver_root string Absolute driver root, without a final separator.
--- @param module_name string Dotted name, e.g. tests.unit.core.test_x.
--- @return string path Absolute file.
function M.path(driver_root, module_name)
	return driver_root .. "/" .. module_name:gsub("%.", "/") .. ".lua"
end

--- The dotted names of every test module of the driver.
--- @param driver_root string Absolute driver root, without a final separator.
--- @return string[] names Meta tests, then unit tests, each sorted.
function M.names(driver_root)
	local names = {}
	for _, directory in ipairs(ROOTS) do
		local found, detail = Discovery.collect(driver_root, directory)
		assert(found, detail)
		assert(#found > 0, "no test module under " .. directory)
		for _, name in ipairs(found) do names[#names + 1] = name end
	end
	return names
end

--- The files of every test module of the driver.
--- @param driver_root string Absolute driver root, without a final separator.
--- @return string[] paths Absolute files, in the order of names().
function M.files(driver_root)
	local paths = {}
	for _, name in ipairs(M.names(driver_root)) do paths[#paths + 1] = M.path(driver_root, name) end
	return paths
end

return M
