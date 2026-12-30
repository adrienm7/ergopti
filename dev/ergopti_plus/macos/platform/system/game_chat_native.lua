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

--- One read of the front window. Without a window the read itself raises.
--- @param kind string Lua type of a usable answer.
--- @param read function (window) -> answer
--- @return any|nil answer
local function front_window(kind, read)
	local ok, answer = pcall(function() return read(hs.window.frontmostWindow()) end)
	return ok and type(answer) == kind and answer or nil
end

--- The front window's frame in points.
--- @return table|nil frame { x, y, w, h }
function M.front_window_frame()
	return front_window("table", function(window) return window:frame() end)
end

--- The front window's identifier.
--- @return number|nil id
function M.front_window_id()
	return front_window("number", function(window) return window:id() end)
end

return M
