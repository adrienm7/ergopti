--- tests/support/driver_package_path.lua

--- ==============================================================================
--- MODULE: Driver Package Path
--- DESCRIPTION:
--- Lets a test process that starts outside the test runner require the driver
--- and the shared modules. Loaded by its file, since nothing can be required yet:
---   dofile(root .. "/" .. path_ids["ergoptia.macos"] .. "/tests/support/driver_package_path.lua")(root)
--- ==============================================================================

--- Puts the driver and the shared modules first in package.path.
--- @param root string The repository root.
--- @return string driver The driver's folder.
return function(root)
	local path_ids = dofile(root .. "/manifest/_generated/paths.lua").ids
	local driver = root .. "/" .. path_ids["ergoptia.macos"]
	local shared = root .. "/" .. path_ids["ergoptia.shared"]
	local patterns = { driver .. "/?.lua", driver .. "/?/init.lua", shared .. "/?.lua", shared .. "/?/init.lua" }
	package.path = table.concat(patterns, ";") .. ";" .. package.path
	return driver
end
