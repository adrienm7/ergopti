--- clipboard/ui/menu_history.lua

--- ==============================================================================
--- MODULE: Clipboard History Menu (Linux)
--- DESCRIPTION:
--- The rows of « Historique du presse-papiers » under Shortcuts: the manifest's
--- clipboard_history_menu decides them and their order, menu_rows.lua what each
--- does, this module how a setting is read and saved here.
---
--- FEATURES & RATIONALE:
--- 1. The settings are read again each time the menu is built: a restored section
---    or an imported configuration applies to what runs without a restart.
--- 2. Forgetting asks first, in a dialog that does not hold the keyboard.
--- ==============================================================================

local M = {}

local ConfigKeys = require("settings._generated.keys")
local I18n = require("core.i18n.engine.i18n")
local ManifestMenu = require("menu.engine.manifest_menu")
local MenuRows = require("clipboard.engine.menu_rows")
local Owner = require("clipboard.engine.history_owner")
local Settings = require("clipboard.engine.clipboard_settings")
local Shared = require("clipboard.engine.settings")

--- A sentence of the interface with its {1}, {2}, {3} filled.
local function filled(key, ...)
	local values = { ... }
	return (I18n.get(key):gsub("{(%d)}", function(index) return values[tonumber(index)] end))
end

--- Builds the submenu's rows.
--- @param ctx table The menu's context (commands, state_getters, on_menu_changed).
--- @param refused function Tells the user that a setting could not be saved.
--- @return table|nil rows
function M.build(ctx, refused)
	Owner.refresh()
	local function redraw()
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end
	--- Saves one setting, then applies it.
	local function commit(key, value)
		if Settings.set(key, value) ~= true then
			refused()
			return false
		end
		Owner.refresh()
		redraw()
		return true
	end
	local function forget()
		local service = Owner.service()
		if not service then return false end
		require("core.ui.ui.async_dialog").confirm(I18n.get("clipboard_history.title"),
			I18n.get("clipboard_history.forget_question"), I18n.get("clipboard_history.action.forget"),
			I18n.get("button.cancel"), function(accepted)
				if not accepted then return end
				service:forget()
				redraw()
			end)
		return true
	end

	local render_ctx = MenuRows.build(ctx, {
		get = Settings.get, commit = commit, translate = I18n.get,
		commands = {
			[ConfigKeys.COMMAND.CLIPBOARD_HISTORY_OPEN] = function()
				return require("core.ui.ui.webview_manager").open_app("clipboard_history")
			end,
			[ConfigKeys.COMMAND.CLIPBOARD_HISTORY_FORGET] = forget,
		},
		turned = function(label, on) require("menu.ui.builder.feature_notice").feature(label, on) end,
	})
	return ManifestMenu.build("clipboard_history_menu", "Shortcuts", nil, nil, render_ctx, {
		["clipboard_history_usage"] = function()
			local service = Owner.service()
			if not service then return {} end
			local rows = {}
			if Owner.refusal() then
				rows = ManifestMenu.template_rows("clipboard_history_unwatched_rows", {}, {}, {})
			elseif Owner.names_no_app() then
				rows = ManifestMenu.template_rows("clipboard_history_unnamed_rows", {}, {}, {})
			end
			rows[#rows + 1] = { label = Shared.usage_text(service:usage(), filled), disabled = true }
			return rows
		end,
	})
end

return M
