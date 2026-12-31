--- menu/ui/typing_trainer.lua

--- ==============================================================================
--- MODULE: Linux Menu Typing Trainer Row
--- DESCRIPTION:
--- Builds the tray's top-level typing trainer row. It opens the trainer's page
--- (common/ui/ergotype, layouts/ui/ergotype.lua) through the menu
--- context's webview manager.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local LOG = "menu.ui.typing_trainer"

--- Builds the typing trainer row.
--- @param ctx table The menu context; `ctx.webview` is the webview manager.
--- @return table|nil The declared command row, or nil when the manifest refuses it.
local function _build_typing_trainer(ctx)
	if not ManifestMenu then
		Logger.error(LOG, "The menu manifest is unavailable — the typing trainer row is not drawn.")
		return nil
	end
	local command = require("settings._generated.keys").COMMAND.TYPING_TRAINER
	return ManifestMenu.command_row("top_level", command, {
		[command] = function()
			-- Loudly, not silently: a row that cannot open its window must say so.
			if type(ctx) ~= "table" or type(ctx.webview) ~= "table" or type(ctx.webview.show) ~= "function" then
				Logger.error(LOG, "No webview manager in the menu context — the typing trainer cannot open.")
				return false
			end
			return require("layouts.ui.ergotype").open(ctx.webview)
		end,
	})
end

M.build = _build_typing_trainer

return M
