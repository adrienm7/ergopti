--- menu/ui/keyboard_map.lua

--- ==============================================================================
--- MODULE: My Keyboard Menu Row
--- DESCRIPTION:
--- The tray root's « See my keyboard » row on macOS: it opens the window that
--- shows what every key does (keyboard/ui/keyboard_map.lua), once the menu has
--- closed.
--- ==============================================================================

local M = {}

local COMMAND = require("settings._generated.keys").COMMAND
local DeferredWork = require("core.timing.engine.deferred_work")
local ManifestMenu = require("menu.engine.manifest_menu")

--- Opens the window, or brings the open one to the front.
local function open()
	return require("core.ui.ui.window_toggle").show(COMMAND.KEYBOARD_MAP)
end

--- Builds the row.
--- @return table rows One row, or none when the manifest refuses it.
function M.rows()
	local command = COMMAND.KEYBOARD_MAP
	local row = ManifestMenu.command_row("top_level", command, {
		[command] = function()
			return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), open,
				"keyboard_map.open")
		end,
	})
	return row and { row } or {}
end

return M
