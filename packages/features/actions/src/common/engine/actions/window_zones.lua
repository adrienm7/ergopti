--- _shared/shortcuts/engine/actions/window_zones.lua

--- ==============================================================================
--- MODULE: Window Zones
--- DESCRIPTION:
--- Where the window actions put a window on its screen: the top and bottom
--- halves, the four quarters and the centre. Pure geometry shared by macOS and
--- Linux; Windows ports it (windows/gestures/engine/window_placement.ahk), and
--- _shared/tests/corpus/window_zones/vectors.json pins the three together.
---
--- FEATURES & RATIONALE:
--- 1. Edges, not sizes, are rounded: two neighbouring zones share their edge
---    whatever the screen size, with no gap and no overlap.
--- 2. A centred window is never moved above or left of its screen: one larger
---    than the screen keeps its title bar and its top-left corner in reach.
--- ==============================================================================

local M = {}

--- The part of the usable screen each action fills, as fractions.
M.ZONES = {
	snap_top          = { x = 0, y = 0, w = 1, h = 0.5 },
	snap_bottom       = { x = 0, y = 0.5, w = 1, h = 0.5 },
	snap_top_left     = { x = 0, y = 0, w = 0.5, h = 0.5 },
	snap_top_right    = { x = 0.5, y = 0, w = 0.5, h = 0.5 },
	snap_bottom_left  = { x = 0, y = 0.5, w = 0.5, h = 0.5 },
	snap_bottom_right = { x = 0.5, y = 0.5, w = 0.5, h = 0.5 },
}

--- The rectangle a zone covers.
--- @param area table The usable screen { x, y, w, h }.
--- @param zone table A ZONES entry.
--- @return table rect { x, y, w, h } in whole units.
function M.place(area, zone)
	local left = math.floor(area.x + area.w * zone.x)
	local top = math.floor(area.y + area.h * zone.y)
	local right = math.floor(area.x + area.w * (zone.x + zone.w))
	local bottom = math.floor(area.y + area.h * (zone.y + zone.h))
	return { x = left, y = top, w = right - left, h = bottom - top }
end

--- Where a window's top-left corner goes to centre it.
--- @param area table The usable screen { x, y, w, h }.
--- @param width number The window's width.
--- @param height number The window's height.
--- @return integer x
--- @return integer y
function M.center(area, width, height)
	return math.floor(area.x + math.max(0, area.w - width) / 2),
		math.floor(area.y + math.max(0, area.h - height) / 2)
end

return M
