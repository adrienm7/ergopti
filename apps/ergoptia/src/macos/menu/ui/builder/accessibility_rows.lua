--- menu/ui/builder/accessibility_rows.lua

--- ==============================================================================
--- MODULE: Accessibility Rows
--- DESCRIPTION:
--- What the tray says while the event taps wait for the macOS Accessibility
--- permission: a first row that shows the steps, a warning dot on each feature
--- that waits, a greyed reason row in its submenu, and the item's tooltip.
---
--- FEATURES & RATIONALE:
--- 1. The full menu, from the first start: the app used to show a menu of its
---    own with a few rows until the grant, and nothing else worked.
--- 2. Settings stay live: a switch or a choice made now is saved and applies
---    with the grant, so only the reason row is greyed.
--- 3. Read Only: the state is the event tap gate's, in memory; the menu is
---    rebuilt by its listener when the permission is granted or removed.
--- ==============================================================================

local M = {}

local COMMAND = require("settings._generated.keys").COMMAND
local EventTapGate = require("keyboard.adapters.event_tap_gate")
local i18n = require("core.i18n.engine.i18n")

-- The renderer and the title dot are required at use: the menu core loads this
-- module before their own collaborators are bound.

-- Shows the steps that grant the permission; the boot registers it.
local _show_steps = nil

--- Whether the event taps wait for the permission.
--- @return boolean
function M.is_waiting()
	return not EventTapGate.is_open()
end

--- The menu-bar item's tooltip while the permission is missing.
--- @return string|nil tooltip Nil once it is granted.
function M.tooltip()
	if not M.is_waiting() then return nil end
	return i18n.get("startup.permission_missing", i18n.get("permission_assistant.accessibility.name"))
end

--- Rebuilds the menu when the permission is granted or removed.
--- @param refresh function The menu's update.
function M.follow(refresh)
	EventTapGate.on_change("menu", refresh)
end

--- Registers what the first row's click runs.
--- @param show_steps function
function M.set_steps(show_steps)
	assert(type(show_steps) == "function", "accessibility_rows.set_steps needs a function")
	_show_steps = show_steps
end

--- The provider of one submenu's greyed reason row.
--- @param menu_key string Manifest menu key.
--- @param row_id string The row's id in that menu.
--- @return function provider Answers no row once the permission is granted.
function M.provider(menu_key, row_id)
	return function()
		if not M.is_waiting() then return {} end
		return require("menu.engine.manifest_menu").status_rows(menu_key, row_id, "waiting") or {}
	end
end

--- The tray's first row while the permission is missing.
--- @return table rows Empty once it is granted.
function M.missing_rows()
	if not M.is_waiting() then return {} end
	local command = COMMAND.ACCESSIBILITY_MISSING
	local row = require("menu.engine.manifest_menu").command_row("top_level", command, { [command] = function() return _show_steps() end })
	return row and { row } or {}
end

--- Adds the warning dot to the title of a feature that waits as a whole. The
--- hotstrings title reads its own status (hotstrings/ui/menu/status.lua), and
--- the AI title keeps its backend's: its models need no permission.
--- @param row table|nil Finished parent row.
--- @return table|nil row The same row.
function M.decorate(row)
	-- « warming » is the health_dot of what waits on the user (menu.toml).
	return require("menu.ui.title_status").decorate(row, M.is_waiting() and "warming" or nil)
end

return M
