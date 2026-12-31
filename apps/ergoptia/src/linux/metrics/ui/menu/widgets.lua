--- metrics/ui/menu/widgets.lua

--- ==============================================================================
--- MODULE: Menu of the Desktop Widgets (Linux)
--- DESCRIPTION:
--- Draws the entry of the widgets in the menu, from the rows every system shares
--- (metrics/engine/view/widgets/widget_menu.lua).
--- ==============================================================================

local M = {}

--- @return table|nil row
local function _build_widgets()
	local WidgetMenu = require("metrics.engine.view.widgets.widget_menu")
	return WidgetMenu.entry(require("menu.engine.manifest_menu"), WidgetMenu.build(require("metrics.ui.widgets.window")))
end

M.build = _build_widgets

return M
