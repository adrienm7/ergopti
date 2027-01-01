--- widgets/ui/menu_widgets.lua

--- ==============================================================================
--- MODULE: Menu of the Desktop Widgets (macOS)
--- DESCRIPTION:
--- Draws the entry of the widgets in the menu, from the rows every system shares
--- (widgets/engine/widget_menu.lua).
--- ==============================================================================

local M = {}

local WidgetMenu = require("widgets.engine.widget_menu")

--- @return table|nil row
function M.build()
	return WidgetMenu.entry(require("menu.engine.manifest_menu"), WidgetMenu.build(require("widgets.ui.window")))
end

return M
