--- _shared/menu/engine/badge_centring_limits.lua

--- ==============================================================================
--- MODULE: Tray Header Pill Centring Limits (shared)
--- DESCRIPTION:
--- The sizes, tolerances and bounds of the tray header pill's centring on the
--- menu AppKit draws (macos/menu/engine/badge_centre.lua and its owner
--- macos/menu/ui/builder/badge_measure.lua), held once (structure plan, Rule A).
--- Only macOS measures its tray menu: Windows and Linux draw no header pill
--- over a native menu whose width they could read. Its delays live in the
--- timing registry ([ui] menu_badge_*). An unknown name raises instead of
--- reading as nil.
--- ==============================================================================

local M = {}

--- The Storage key of the persisted widths.
M.STORAGE_KEY = "menu_badge_centring_v1"

--- Widths kept in the persisted record, the oldest dropped first.
M.MAX_ENTRIES = 24

--- How far, in points, two measurements of one menu may differ and still be
--- the same width (AppKit rounds a menu to whole backing pixels).
M.SAME_WIDTH_POINTS = 0.5

--- How far, in points, the pill's centre may stand from the menu's middle.
M.CENTRED_POINTS = 1

--- Widest menu AppKit draws on any screen, in points: a larger value is not a menu.
M.MAX_MENU_POINTS = 4000

--- Measurements of one content that may disagree before it is refused.
M.MAX_ATTEMPTS = 3

--- Openings in a row that found no menu window before the content is refused.
M.MAX_MISSES = 3

return setmetatable(M, {
	__index = function(_, name) error("unknown badge centring limit " .. tostring(name), 2) end,
	__newindex = function(_, name) error("the badge centring limits are fixed: " .. tostring(name), 2) end,
})
