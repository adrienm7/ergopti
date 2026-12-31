--- common/tests/lua/module_roots/runner.lua

--- ==============================================================================
--- MODULE: Runner Module Roots
--- DESCRIPTION:
--- Makes a unit runner load each module a package mounts in the app tree from the
--- package's own file, so that the suites prove what the copies are replaced by.
---
--- FEATURES & RATIONALE:
--- 1. The order stays that of package.path: a file it finds elsewhere than at the
---    module's place in the app comes first, whether the driver owns it or a test
---    puts the folder of a double in front.
--- 2. A module keeps the name of its place in the app, which a shipped traceback
---    shows and by which the drivers and the tests recognize a source.
--- 3. It takes the place of the searcher that reads package.path, and asks it for
---    everything else: the tests count on there being one, right after preload.
--- ==============================================================================

local M = {}

local ModuleRoots = require("core.lifecycle.engine.module_roots")

local FILE_SEARCHER = 2
-- A test may replace io.open while a module loads; the native loader never sees it.
local open_file = io.open

--- The package file each module was last loaded from, by module name.
M.served = {}
--- The searcher that reads package.path alone, for a test of the native one.
M.native_searcher = nil

--- A path without its `folder/..` steps: an earlier test may have put the same
--- folder in package.path through the driver beside it.
local function direct(path)
	local shorter, steps = path, nil
	repeat shorter, steps = shorter:gsub("/[^/.][^/]*/%.%./", "/", 1) until steps == 0
	return shorter
end

--- The package file of a module, unless package.path finds another file first.
--- @param repository string Absolute repository root.
--- @param drivers_root string Absolute folder of the drivers and the shared tree.
--- @param roots table[] `{ id, folder }` pairs in search order.
--- @param name string Dotted module name.
--- @return string|nil file Absolute path of the package file.
--- @return string|nil place Absolute path of the module in the app tree.
local function package_file(repository, drivers_root, roots, name)
	local base = name:gsub("%.", "/")
	local found = package.searchpath(name, package.path)
	if found then found = direct(found) end
	for _, root in ipairs(roots) do
		for _, relative in ipairs({ base .. ".lua", base .. "/init.lua" }) do
			local place = drivers_root .. "/" .. root.folder .. "/" .. relative
			local file = ModuleRoots.file(repository, root.id, relative)
			if file and (found == nil or found == place) then return file, place end
		end
	end
	return nil
end

--- Makes require() load the mounted modules of one driver from their packages.
--- @param drivers_root string Absolute folder of the drivers and the shared tree.
--- @param driver string The driver's folder, which is also its root in the table.
function M.install(drivers_root, driver)
	local paths = require("core.text._generated.repo_paths")
	local drivers = assert(paths.ids["ergoptia.shared"]:match("^(.*)/[^/]+$"), "the shared tree has no parent")
	assert(drivers_root:sub(-#drivers) == drivers, "the unit runner is outside its repository")
	local repository = drivers_root:sub(1, -#drivers - 2)
	local roots = { { id = driver, folder = driver }, { id = "shared", folder = "common" } }
	local searchers = package.searchers or package.loaders
	local by_path = assert(searchers[FILE_SEARCHER], "require has no Lua file searcher")
	M.native_searcher = by_path
	searchers[FILE_SEARCHER] = function(name)
		local file, place = package_file(repository, drivers_root, roots, name)
		if file == nil then return by_path(name) end
		local handle = assert(open_file(file, "rb"))
		local text = assert(handle:read("*a"))
		handle:close()
		M.served[name] = file
		return assert(load(text, "@" .. place)), place
	end
end

return M
