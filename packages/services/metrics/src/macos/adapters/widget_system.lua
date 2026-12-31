--- metrics/adapters/widget_system.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, What macOS Tells Them
--- DESCRIPTION:
--- The date of a file and the appearance of the system, as the desk of the widgets asks
--- for them (metrics/ui/widgets/desk.lua).
--- ==============================================================================

local M = {}

local hs = hs

--- When a file last changed, in seconds; 0 without one.
--- @param file string|nil
--- @return number
function M.changed_at(file)
	local attributes = file and hs.fs.attributes(file)
	return attributes and attributes.modification or 0
end

--- Whether macOS shows its windows dark.
--- @return boolean
function M.is_dark()
	return hs.host.interfaceStyle() == "Dark"
end

return M
