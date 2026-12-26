--- _shared/tests/lua/core_lifecycle/driver_tests.lua

--- ==============================================================================
--- MODULE: Test Files Of A Driver
--- DESCRIPTION:
--- The one place that knows where the driver's unit and meta tests are, for the
--- runners and for the tests that scan the suite. The Lua twin of driver-tests.cjs
--- and driver-files.cjs in the tools.
---
--- FEATURES & RATIONALE:
--- 1. A module of packages/ keeps the unit tests of its drivers in its own folder,
---    packages/<group>/<module>/tests/<driver>/unit/. The runners load them in
---    place, without a copy, under the name they would have in the driver's tests:
---    tests/unit/<module>/ (tap-hold becomes tap_hold).
--- 2. That name is the one identity of a test: the manifest, the module groups, the
---    timings and --files spell it, wherever the file sits.
--- 3. A name held by both places is refused: one file would hide the other.
--- ==============================================================================

local M = {}

local Native = require("luv")
local Discovery = require("tests.lua.core.runner_discovery")

local ROOTS = { "tests/meta", "tests/unit" }
local MODULE_ROOT = "tests/unit/"

-- What modules keep, by driver root: absolute file by dotted name.
local kept_by_root = {}
-- The dotted names install() lets require() load, of every driver root.
local loadable = {}

--- Lists the folders directly inside one folder, sorted.
--- @param path string Absolute folder.
--- @return string[] names Folder names.
local function folders(path)
	local scan = assert(Native.fs_scandir(path))
	local names = {}
	while true do
		local name, kind = Native.fs_scandir_next(scan)
		if not name then break end
		if kind == "directory" then names[#names + 1] = name end
	end
	table.sort(names)
	return names
end

--- Finds every module that keeps unit tests of one driver.
--- @param driver_root string Absolute driver root, the platform folder of the application.
--- @return table roots Absolute test folder by logical folder, e.g. tests/unit/apps/.
local function module_folders(driver_root)
	local repository, driver = driver_root:match("^(.*)/[^/]+/[^/]+/[^/]+/([^/]+)$")
	assert(repository, "the driver root is not inside the repository: " .. driver_root)
	local packages = repository .. "/packages"
	local roots = {}
	for _, group in ipairs(folders(packages)) do
		for _, module_name in ipairs(folders(packages .. "/" .. group)) do
			local root = packages .. "/" .. group .. "/" .. module_name .. "/tests/" .. driver .. "/unit"
			if Native.fs_stat(root) then
				local logical = MODULE_ROOT .. module_name:gsub("-", "_") .. "/"
				assert(not roots[logical], "two modules share the test folder " .. logical)
				roots[logical] = root
			end
		end
	end
	return roots
end

--- The Lua files the modules keep for a driver, fixtures included.
--- @param driver_root string Absolute driver root, without a final separator.
--- @return table files Absolute file by dotted name.
local function kept(driver_root)
	if kept_by_root[driver_root] then return kept_by_root[driver_root] end
	local files = {}
	for logical, root in pairs(module_folders(driver_root)) do
		local found, detail = Discovery.files(root, function(name) return name:match("%.lua$") ~= nil end, {})
		assert(found, detail)
		for _, file in ipairs(found) do
			local relative = logical .. file:sub(#root + 2)
			assert(not Native.fs_stat(driver_root .. "/" .. relative),
				"a test exists both beside its module and in the driver: " .. relative)
			files[(relative:gsub("%.lua$", ""):gsub("/", "."))] = file
		end
	end
	kept_by_root[driver_root] = files
	return files
end

--- The dotted names of the tests the modules keep.
--- @param driver_root string Absolute driver root, without a final separator.
--- @return string[] names Sorted.
function M.kept_names(driver_root)
	local names = {}
	for name in pairs(kept(driver_root)) do
		if name:match("%.test_[^.]+$") then names[#names + 1] = name end
	end
	table.sort(names)
	return names
end

--- Lets require() load the files the modules keep, under their driver names.
--- @param driver_root string Absolute driver root, without a final separator.
function M.install(driver_root)
	local files = kept(driver_root)
	for name in pairs(files) do loadable[name] = true end
	-- Last: the runtime's own file searcher keeps its place, which tests replace.
	table.insert(package.searchers or package.loaders, function(name)
		local file = files[name]
		if file then return assert(loadfile(file)), file end
	end)
end

--- Whether require() loads this name from a module's folder. package.path does not hold
--- it, so a search there fails after trying every template.
--- @param module_name string Dotted name.
--- @return boolean
function M.loads(module_name)
	return loadable[module_name] == true
end

--- The file of one test module.
--- @param driver_root string Absolute driver root, without a final separator.
--- @param module_name string Dotted name, e.g. tests.unit.core.test_x.
--- @return string path Absolute file.
function M.path(driver_root, module_name)
	return kept(driver_root)[module_name] or driver_root .. "/" .. module_name:gsub("%.", "/") .. ".lua"
end

--- The dotted names of every test module of the driver.
--- @param driver_root string Absolute driver root, without a final separator.
--- @return string[] names Meta tests, then unit tests.
function M.names(driver_root)
	local names = {}
	for _, directory in ipairs(ROOTS) do
		local found, detail = Discovery.collect(driver_root, directory)
		assert(found, detail)
		assert(#found > 0, "no test module under " .. directory)
		for _, name in ipairs(found) do names[#names + 1] = name end
	end
	for _, name in ipairs(M.kept_names(driver_root)) do names[#names + 1] = name end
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
