--- menu/ui/keyboard_map.lua

--- ==============================================================================
--- MODULE: Linux Menu Keyboard Map Row
--- DESCRIPTION:
--- Builds the tray's top-level « See my keyboard » row, which opens the shared
--- page (common/ui/keyboard_map, keyboard/ui/keyboard_map.lua).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local LOG = "menu.ui.keyboard_map"

--- Builds the row.
--- @return table|nil The declared command row, or nil when the manifest refuses it.
local function _build_keyboard_map()
	if not ManifestMenu then
		Logger.error(LOG, "The menu manifest is unavailable — the keyboard map row is not drawn.")
		return nil
	end
	local command = require("settings._generated.keys").COMMAND.KEYBOARD_MAP
	return ManifestMenu.command_row("top_level", command, {
		[command] = function() return require("core.ui.ui.webview_manager").open_app(command) end,
	})
end

M.build = _build_keyboard_map

return M
