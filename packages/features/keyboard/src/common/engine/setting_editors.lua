--- _shared/keyboard/engine/setting_editors.lua

--- ==============================================================================
--- MODULE: Setting Editors
--- DESCRIPTION:
--- The action picker each menu row of a setting opens, kept under a reference to
--- that setting, so that another window (« My keyboard ») opens the very same
--- one. A row offers its opener when the menu is built; the next build replaces
--- it, with the assignment it then shows.
--- ==============================================================================

local M = {}

local _openers = {}

--- A reference as one string, whatever the order its fields were written in.
--- @param ref table Names and strings: { family = "tap_hold", key = "tab", slot = "tap" }.
--- @return string|nil key nil for what is no reference.
function M.key(ref)
	if type(ref) ~= "table" then return nil end
	local parts = {}
	for name, value in pairs(ref) do
		if type(name) ~= "string" or type(value) ~= "string" then return nil end
		parts[#parts + 1] = name .. "=" .. value
	end
	table.sort(parts)
	return #parts > 0 and table.concat(parts, "\0") or nil
end

--- Keeps what opens the editor of a setting.
--- @param ref table The setting.
--- @param open function Opens its picker.
function M.offer(ref, open)
	local key = M.key(ref)
	if key == nil or type(open) ~= "function" then error("A setting editor needs its reference and its opener.", 2) end
	_openers[key] = open
end

--- Whether a setting's editor can be opened.
--- @param ref any
--- @return boolean
function M.has(ref)
	local key = M.key(ref)
	return key ~= nil and _openers[key] ~= nil
end

--- Opens a setting's editor.
--- @param ref any
--- @return boolean known false when no row offers one.
function M.open(ref)
	local open = _openers[M.key(ref) or ""]
	if open == nil then return false end
	open()
	return true
end

return M
