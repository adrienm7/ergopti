--- platform/system/game_chat_native.lua

--- ==============================================================================
--- MODULE: Game Chat Native Adapter (macOS)
--- DESCRIPTION:
--- The front window reads of game chat mode (platform/system/game_chat_ports.lua
--- owns their logic): its frame for the chat detection's capture region and
--- its identity for the capture's window.
---
--- FEATURES & RATIONALE:
--- 1. Raw answers, no policy: each read returns nil when Hammerspoon has no
---    front window or refuses the read, and the port decides what that means.
--- ==============================================================================

local M = {}

--- The front window, nil when none can be read.
--- @return userdata|nil window
local function front_window()
	local ok, window = pcall(hs.window.frontmostWindow)
	if not ok then return nil end
	return window
end

--- The front window's frame in points.
--- @return table|nil frame { x, y, w, h }
function M.front_window_frame()
	local window = front_window()
	if window == nil then return nil end
	local read, frame = pcall(function() return window:frame() end)
	return read and type(frame) == "table" and frame or nil
end

--- The front window's identifier.
--- @return number|nil id
function M.front_window_id()
	local window = front_window()
	if window == nil then return nil end
	local read, id = pcall(function() return window:id() end)
	return read and type(id) == "number" and id or nil
end

return M
