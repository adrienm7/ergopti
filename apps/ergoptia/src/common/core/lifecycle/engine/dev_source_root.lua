--- common/core/lifecycle/engine/dev_source_root.lua

--- ==============================================================================
--- MODULE: Developer Source Root
--- DESCRIPTION:
--- Resolves the clone a developer launcher runs the driver from: the launcher
--- names the clone root in one environment variable, and the running driver
--- must sit at that root's driver folder.
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: macOS and Linux each spelled the same
---    validation; each driver passes only its own folder inside a clone.
--- 2. Fail fast: a root that is not a plain absolute path, or that names a
---    clone the driver does not run from, raises instead of silently running
---    a developer build from the wrong tree.
--- 3. Pure: the environment reader and the driver folder are parameters.
--- ==============================================================================

local Identifiers = require("core.text._generated.identifiers")

local M = {}

--- Environment variable naming the clone root, set only by a developer launcher.
M.ENVIRONMENT = Identifiers.dev_source.environment

--- Resolves the clone root of a developer run.
--- @param getenv function Environment reader.
--- @param driver_dir string|nil Absolute folder of the running driver.
--- @param driver_subpath string The driver folder inside a clone, e.g. "/apps/ergoptia/src/linux".
--- @return string|nil root Clone root, or nil for an ordinary run.
function M.resolve(getenv, driver_dir, driver_subpath)
	local root = getenv(M.ENVIRONMENT)
	if root == nil or root == "" then return nil end
	if type(root) ~= "string" or root:sub(1, 1) ~= "/" or root:sub(-1) == "/" then
		error(M.ENVIRONMENT .. " is not a plain absolute clone path", 0)
	end
	if driver_dir ~= root .. driver_subpath then
		error(string.format("%s names the clone %s, but this driver runs from %s",
			M.ENVIRONMENT, root, tostring(driver_dir)), 0)
	end
	return root
end

return M
