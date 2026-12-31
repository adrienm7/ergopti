--- metrics/ui/menu/widgets.lua

--- ==============================================================================
--- MODULE: Menu of the Desktop Widgets (macOS)
--- DESCRIPTION:
--- Draws the entry of the widgets in the menu, from the rows every system shares
--- (metrics/engine/view/widgets/widget_menu.lua).
--- ==============================================================================

local M = {}

local WidgetMenu = require("metrics.engine.view.widgets.widget_menu")

--- @return table|nil row
function M.build()
	return WidgetMenu.entry(require("menu.engine.manifest_menu"), WidgetMenu.build(require("metrics.ui.widgets.window")))
end

return M
