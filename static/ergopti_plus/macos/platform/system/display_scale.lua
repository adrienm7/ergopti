--- platform/system/display_scale.lua

--- ==============================================================================
--- MODULE: Display Scale Adapter (Hammerspoon)
--- DESCRIPTION:
--- The backing scale factor of the screen the pointer is on (1 on an external
--- display, 2 on Retina). A library image of the anti-sleep auto-clicker
--- records it when a button is drawn with screencapture's selection, whose PNG
--- has that many pixels per point; the launcher's vision worker reports the
--- same factor for window captures, so the matcher resizes the image by the
--- exact ratio (docs/design/screen-vision.md).
---
--- FEATURES & RATIONALE:
--- 1. The pointer's screen: the selection ends under the pointer, on the
---    screen the region was drawn on.
--- 2. Unknown is an answer: a screen that disappeared or an hs.* failure gives
---    nil and the library keeps the image without a capture scale.
--- ==============================================================================

local M = {}

local hs = hs

--- @return number|nil scale Backing scale factor of the pointer's screen; nil when it cannot be read.
function M.pointer_screen_scale()
	local ok, scale = pcall(function()
		local screen = hs.mouse.getCurrentScreen()
		local mode = screen and screen:currentMode()
		return mode and mode.scale or nil
	end)
	if ok and type(scale) == "number" and scale > 0 then return scale end
	return nil
end

return M
