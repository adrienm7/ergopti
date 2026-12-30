--- clipboard/engine/ports.lua

--- ==============================================================================
--- MODULE: Clipboard History Ports
--- DESCRIPTION:
--- Checks that a driver gives a part of the clipboard history all it needs, so
--- that a forgotten one is an error at the start and not at the first copy.
--- ==============================================================================

local M = {}

-- What each part asks of its driver.
local NEEDS = {
	watcher = { "every", "cancel", "count", "is_own", "holder", "front", "describe", "read", "fetch", "pictures",
		"copied" },
	window = { "later", "destination", "insert", "copy", "keys", "base64", "close" },
	menu = { "get", "commit", "translate" },
}

--- Fails when a function is missing.
--- @param part string A key of NEEDS.
--- @param ports table
function M.check(part, ports)
	for _, name in ipairs(NEEDS[part]) do
		if type(ports[name]) ~= "function" then error("The clipboard history " .. part .. " needs « " .. name .. " ».", 3) end
	end
end

return M
