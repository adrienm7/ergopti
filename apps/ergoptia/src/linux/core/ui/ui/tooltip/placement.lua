--- core/ui/ui/tooltip/placement.lua

--- ==============================================================================
--- MODULE: Caret Placement (Linux)
--- DESCRIPTION:
--- Where a window goes to sit where the hotstring preview does: under the caret, else
--- at the bottom of the focused window. The anchor is the preview's own
--- (core/ui/ui/tooltip/preview.lua) and the geometry is the shared tooltip's.
--- ==============================================================================

local M = {}

local Layout = require("core.ui.engine.tooltip.layout")
local Config = require("core.ui.ui.tooltip.config")
local Preview = require("core.ui.ui.tooltip.preview")

--- The corner of a window of a size.
--- @param size table { w, h } in pixels.
--- @return table|nil position { x, y }; nil when nothing on screen could be located
---   (always on Wayland, whose compositor places windows itself).
function M.at_caret(size)
	local anchor = Preview.resolve_anchor()
	if not anchor then return nil end
	local style = Config.load()
	return Layout.compute_position(anchor, size, Preview.screen_frame(), {
		caret_offset_x  = style.positioning.caret_offset_x,
		caret_offset_y  = style.positioning.caret_offset_y,
		window_offset_y = style.positioning.window_offset_y,
		screen_margin   = style.layout.screen_margin,
	})
end

return M
