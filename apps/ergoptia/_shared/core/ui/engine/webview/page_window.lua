--- core/ui/engine/webview/page_window.lua

--- ==============================================================================
--- MODULE: Page Window
--- DESCRIPTION:
--- What the session windows of the Lua drivers have in common before any native
--- call: the options each one needs, and the closed window built from them.
---
--- FEATURES & RATIONALE:
--- 1. Refuses at creation: a host that forgot an option fails when it is loaded,
---    not when a person opens its window.
--- ==============================================================================

local M = {}

--- Creates a closed window from its options.
--- @param class table The driver's window class, used as metatable.
--- @param options table What the driver's window needs; kept as `options`.
--- @param required table List of the option names that may not be missing.
--- @return table window
function M.create(class, options, required)
	if type(options) ~= "table" then error("a session window needs its options", 3) end
	for _, field in ipairs(required) do
		if options[field] == nil then error("a session window needs its " .. field, 3) end
	end
	return setmetatable({ options = options, active = nil }, class)
end

return M
