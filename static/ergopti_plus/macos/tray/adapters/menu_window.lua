--- tray/adapters/menu_window.lua

--- ==============================================================================
--- MODULE: Tray Menu Window Adapter (Hammerspoon)
--- DESCRIPTION:
--- Reads the frame of the tray menu while AppKit shows it, and the macOS
--- version its layout belongs to, for the header pill's centring
--- (menu/ui/builder/badge_measure.lua).
---
--- FEATURES & RATIONALE:
--- 1. The Window Server, Not Accessibility: the tray menu belongs to this very
---    process, whose Accessibility server answers on the thread that would be
---    waiting for it, so an AX read of it waits out the whole messaging timeout
---    (docs/memory/macos-hammerspoon.md, project-macos-ax-reads-unanswered-and-self).
---    hs.window.list reads CGWindowListCopyWindowInfo instead: no permission, no
---    message to this process, and the open menu is one of its windows.
--- 2. The Root Menu Alone: AppKit draws a menu, and each open submenu, in a
---    window of the pop-up menu level (kCGPopUpMenuWindowLevel, 101). The root
---    one hangs from the status item: it overlaps the item horizontally and
---    stands highest. A submenu opens beside it, from a lower row. Only the
---    horizontal position is compared: hs.menubar:frame() turns its vertical
---    one with the main screen's height, and the window list counts from the
---    primary screen, which differ on a Mac with two displays.
--- 3. Closed Answers: every refusal is a closed token the owner logs.
--- ==============================================================================

local M = {}

local hs = hs

-- The window level AppKit draws menus at (CGWindowLevel.h, kCGPopUpMenuWindowLevelKey).
M.POPUP_MENU_LAYER = 101

--- The frame of the status item, in screen coordinates with the origin at the top left.
--- @param menubar any The live hs.menubar.
--- @return table|nil frame { x, w }: only the horizontal extent is comparable.
local function status_item_frame(menubar)
	if menubar == nil then return nil end
	local ok, frame = pcall(function() return menubar:frame() end)
	if not ok or frame == nil then return nil end
	if type(frame.x) ~= "number" or type(frame.w) ~= "number" then return nil end
	return { x = frame.x, w = frame.w }
end

--- The frame of the tray's root menu while it is open.
--- @param menubar any The live hs.menubar the menu hangs from.
--- @return table|nil frame { x, y, w, h } in points.
--- @return string|nil error "not_open", "no_status_item", "no_window_list" or "no_process_id".
function M.root_menu_frame(menubar)
	local item = status_item_frame(menubar)
	if item == nil then return nil, "no_status_item" end
	local info = hs.processInfo
	local pid = type(info) == "table" and info.processID or nil
	if type(pid) ~= "number" then return nil, "no_process_id" end
	local ok, windows = pcall(hs.window.list, true)
	if not ok or type(windows) ~= "table" then return nil, "no_window_list" end
	local found = nil
	for _, window in ipairs(windows) do
		local bounds = type(window) == "table" and window.kCGWindowBounds or nil
		if type(bounds) == "table" and type(bounds.Width) == "number"
			and window.kCGWindowOwnerPID == pid and window.kCGWindowLayer == M.POPUP_MENU_LAYER then
			local x, y, w = bounds.X, bounds.Y, bounds.Width
			local overlaps = x < item.x + item.w and x + w > item.x
			if overlaps and (found == nil or y < found.y) then
				found = { x = x, y = y, w = w, h = bounds.Height }
			end
		end
	end
	if found == nil then return nil, "not_open" end
	return found, nil
end

--- The macOS version, as major.minor.patch.
--- @return string|nil version
function M.os_version()
	local ok, version = pcall(hs.host.operatingSystemVersion)
	if not ok or type(version) ~= "table" or type(version.major) ~= "number" then return nil end
	return string.format("%d.%d.%d", version.major, version.minor or 0, version.patch or 0)
end

return M
