--- _shared/core/logger/engine/followed_config_dir.lua

--- ==============================================================================
--- MODULE: Followed Configuration Directory
--- DESCRIPTION:
--- The admission of the configuration directory a driver's log redactor
--- masks: the path owner hands it over at initialization and after each
--- committed move, so a line written after the user changes folders hides the
--- new folder's names, not the old ones.
---
--- FEATURES & RATIONALE:
--- 1. One rule on both Lua drivers: the macOS logger and the Linux log sink
---    each spelled it; each keeps its own value and names itself in the error.
--- 2. Fail fast: anything but a path, nil or "" raises at the caller of the
---    driver's follow_config_dir.
--- ==============================================================================

local M = {}

--- Admits a followed configuration directory.
--- @param dir string|nil Absolute directory, or nil/"" while none is resolved.
--- @param owner string The driver module, named in the error.
--- @return string|nil dir The directory to follow, nil while none is resolved.
function M.admit(dir, owner)
	if dir ~= nil and type(dir) ~= "string" then
		error(owner .. ": the followed configuration directory must be a path", 3)
	end
	return (dir ~= nil and dir ~= "") and dir or nil
end

return M
