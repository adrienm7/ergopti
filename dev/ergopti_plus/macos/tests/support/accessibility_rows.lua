--- tests/support/accessibility_rows.lua

--- ==============================================================================
--- MODULE: Reading The Accessibility Rows Of A Built Tray
--- DESCRIPTION:
--- Finds what a top-level submenu says about the missing Accessibility
--- permission (menu/ui/builder/accessibility_rows.lua).
--- ==============================================================================

local M = {}

--- Reads one submenu of a built tray.
--- @param menu table Built top-level rows.
--- @param title_key string Locale key of the submenu's title.
--- @return integer reasons Greyed rows saying that the feature waits.
--- @return boolean dotted Whether the title carries the warning dot.
function M.reasons(menu, title_key)
	local get = require("core.i18n.engine.i18n").get
	local dot = require("menu.ui.title_status").dot("warming")
	local title, waiting = get(title_key), get("menu.accessibility.waiting")
	for _, row in ipairs(menu) do
		if tostring(row.title):sub(1, #title) == title then
			local found = 0
			for _, child in ipairs(row.menu) do
				if child.title == waiting and child.disabled then found = found + 1 end
			end
			return found, row.title:sub(-#dot) == dot
		end
	end
	error("the tray draws no " .. title_key .. " row", 2)
end

return M
