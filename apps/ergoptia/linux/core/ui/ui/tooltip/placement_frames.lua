--- core/ui/ui/tooltip/placement_frames.lua

--- ==============================================================================
--- MODULE: Preview Placement Frames (Linux)
--- DESCRIPTION:
--- The two frames a tooltip is placed by under X11: the screen it is clamped in,
--- and the focused window it falls back to when no caret is known.
---
--- FEATURES & RATIONALE:
--- 1. No child process on the usual path. Every draw asks, on the loop that
---    reads the keyboard; the `sh` and `xdotool` this ran held the next key for
---    about 8 ms. The daemon's own X connection answers instead.
--- 2. xdotool stays for a connection in trouble only, as in window_info: a
---    server that answered "no window" is not asked again another way.
--- ==============================================================================

local M = {}

local DisplayServer = require("core.ui.engine.display_server")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local X11Focus = require("platform.focus.x11_focus")

--- The screen's frame.
--- @return table|nil frame { x, y, w, h }; nil outside X11 or without an answer.
function M.screen()
	if not DisplayServer.is_x11() then return nil end
	local frame, trouble = X11Focus.screen_frame()
	if frame or not trouble then return frame end
	local out = Shell.exec_line(SystemCommands.path("xdotool") .. " getdisplaygeometry 2>/dev/null")
	local w, h = tostring(out or ""):match("^(%d+)%s+(%d+)$")
	return w and h and { x = 0, y = 0, w = tonumber(w), h = tonumber(h) } or nil
end

--- The focused window's frame.
--- @return table|nil frame { x, y, w, h }; nil outside X11 or when no window is active.
function M.focused_window()
	if not DisplayServer.is_x11() then return nil end
	local frame, trouble = X11Focus.active_frame()
	if frame or not trouble then return frame end
	local geometry = Shell.exec(SystemCommands.path("xdotool") .. " getactivewindow getwindowgeometry --shell 2>/dev/null")
	local x = tonumber(geometry:match("X=(%-?%d+)"))
	local y = tonumber(geometry:match("Y=(%-?%d+)"))
	local w = tonumber(geometry:match("WIDTH=(%d+)"))
	local h = tonumber(geometry:match("HEIGHT=(%d+)"))
	return x and y and w and h and { x = x, y = y, w = w, h = h } or nil
end

return M
