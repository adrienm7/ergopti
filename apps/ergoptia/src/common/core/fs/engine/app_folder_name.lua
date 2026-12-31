--- common/core/fs/engine/app_folder_name.lua

--- ==============================================================================
--- MODULE: Application Folder Name (shared)
--- DESCRIPTION:
--- Whether a folder name is the application's, current or former, on one Lua
--- driver: a logs folder the user chose under such a name is used as it is,
--- never given a second application folder inside it. Both Lua drivers carried
--- the same function; the names come from the generated app_dirs data.
--- ==============================================================================

local AppDirs = require("core.fs._generated.app_dirs")

local M = {}

--- Whether a folder name is the application's on a driver.
--- @param name string|nil Last component of a folder.
--- @param driver string "macos" or "linux".
--- @return boolean
function M.is(name, driver)
	local current = assert(AppDirs[driver], "unknown driver " .. tostring(driver)).folder_name
	if name == current then return true end
	for _, former in ipairs(assert(AppDirs.migration["former_" .. driver], "no former names for " .. driver)) do
		if name == former then return true end
	end
	return false
end

return M
