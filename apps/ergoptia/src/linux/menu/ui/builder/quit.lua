--- menu/ui/builder/quit.lua

--- ==============================================================================
--- MODULE: Linux Menu Quit Row
--- DESCRIPTION:
--- Builds the tray's Quit row. The root (menu/ui/builder/builder.lua) holds it
--- back and appends it last, after the manifest's declared order.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
if not ok_mm or type(ManifestMenu) ~= "table" then ManifestMenu = nil end

local ask_yes_no = require("menu.ui.builder.dialogs").ask_yes_no
local plain_markup = require("menu.ui.builder.dialogs").plain_markup

local LOG = "menu.ui.builder.quit"

--- Builds the quit item.
--- @param ctx table Menu context; on_quit is the daemon's quit request.
--- @return table|nil The declared Quit row.
local function _build_quit(ctx)
	return ManifestMenu.command_row("top_level", "quit", {
		quit = function()
			Logger.info(LOG, "Quit requested via tray menu.")
			if not ctx.on_quit then return end
			-- Only an explicit false is a refusal: the owner answers false for the
			-- causes of the shared quit admission (core/lifecycle/engine/shutdown/quit_request.lua), as the
			-- macOS menu does, and the user is told with the one notice.
			-- A user who answers the question with Cancel gets no notice either.
			local answer = require("core.lifecycle.engine.shutdown.quit_confirmation").run({
				ask = function(title, text, quit_label, cancel_label)
					return ask_yes_no(title, plain_markup(text), quit_label, cancel_label)
				end,
				get = i18n_safe,
				quit = ctx.on_quit,
			})
			if answer == false then
				require("menu.ui.builder.feature_notice").quit_refused(i18n_safe)
			end
		end,
	})
end

M.build = _build_quit

return M
