--- common/widgets/engine/widget_menu.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Menus
--- DESCRIPTION:
--- What the rows of the widgets do on macOS and Linux: their entry of the application's
--- menu, and the menu a right click on a widget opens. The rows are the shared manifest's
--- (menu/data/menu.toml); Windows gives the same commands in widgets/ui/menu_widgets.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Without a widget, the rows that show, hide or lock open the gallery: none is a dead
---    end for who has not added one yet.
--- 2. A locked widget lets the mouse through, so only the application's menu unlocks it.
--- ==============================================================================

local M = {}

local COMMAND = require("settings.engine.keys").COMMAND
local Service = require("widgets.engine.widget_service")

--- What each row does; the settings are those of a widget when the menu is one's.
local ACTS = {
	add = function(window) return window.open("gallery") end,
	settle = function(window, id) return window.open(id and tostring(id) or "settings") end,
	show = function(window) return window.toggle() end,
	lock = function(window) return window.lock() end,
	remove = function(_, id) Service.desk():remove(id) end,
}

--- The rows of the two menus, what each does and the state that ticks it.
M.WIRING = {
	{ id = COMMAND.DESKTOP_WIDGETS_ADD, act = "add" },
	{ id = COMMAND.DESKTOP_WIDGETS_OPEN, act = "settle" },
	{ id = COMMAND.DESKTOP_WIDGETS_SHOWN, act = "show", ticks = "desktop_widgets_visible", is_on = Service.is_visible },
	{ id = COMMAND.DESKTOP_WIDGETS_LOCKED, act = "lock", ticks = "desktop_widgets_locked", is_on = Service.is_locked },
	{ id = COMMAND.DESKTOP_WIDGET_SETTINGS, act = "settle" },
	{ id = COMMAND.DESKTOP_WIDGET_ANOTHER, act = "add" },
	{ id = COMMAND.DESKTOP_WIDGET_LOCK, act = "lock" },
	{ id = COMMAND.DESKTOP_WIDGET_HIDE, act = "show" },
	{ id = COMMAND.DESKTOP_WIDGET_REMOVE, act = "remove" },
}

--- @param window table { open(target), toggle(), lock() }
--- @param id integer|nil The widget the menu is about.
--- @return table commands
function M.build(window, id)
	local commands = {}
	for _, wire in ipairs(M.WIRING) do
		commands[wire.id] = function() return ACTS[wire.act](window, id) end
	end
	return commands
end

--- The entry of the widgets in the application's menu.
--- @param renderer table The manifest renderer of the system.
--- @param commands table Those of build().
--- @return table|nil row
function M.entry(renderer, commands)
	local getters = {}
	for _, wire in ipairs(M.WIRING) do
		if wire.ticks then getters[wire.ticks] = wire.is_on end
	end
	local rows = renderer.build("widgets_menu", "Widgets", nil, nil, { state_getters = getters, commands = commands })
	return rows and renderer.group_row("top_level", "widgets", rows) or nil
end

--- The menu a right click on a widget opens.
--- @param renderer table The manifest renderer of the system.
--- @param commands table Those of build(), for this widget.
--- @return table rows
function M.of_widget(renderer, commands)
	return renderer.build("desktop_widget_menu", "Widgets", nil, nil, { commands = commands })
end

--- What the mouse asks of a widget: its drag, its size, its menu.
--- @param owners function owners() -> table the menu renderer of the system, table the window of the page
--- @return table handlers { moving, dropped, stretched, menu } for the listen() of a painter.
function M.mouse_handlers(owners)
	return {
		moving = function(...) return Service.desk():moving(...) end,
		dropped = function(...) Service.desk():dropped(...) end,
		stretched = function(...) Service.desk():stretched(...) end,
		menu = function(id)
			local renderer, window = owners()
			return M.of_widget(renderer, M.build(window, id))
		end,
	}
end

return M
