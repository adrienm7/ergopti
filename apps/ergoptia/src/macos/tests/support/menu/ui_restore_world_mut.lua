--- tests/support/menu/ui_restore_world_mut.lua

--- ==============================================================================
--- MODULE: UI Restore World
--- DESCRIPTION:
--- The expected log lines and reload doubles both deferred reload suites use.
--- ==============================================================================

local PREFIX = "ui_restore: "

local CLOSED = "info " .. PREFIX .. "All protected UIs closed — firing deferred reload."

--- A reload callback that notes its name when it runs.
local function reload(ran, name)
	return function() ran[#ran + 1] = name end
end

return {
	PREFIX = PREFIX,
	CLOSED = CLOSED,
	reload = reload,
}
