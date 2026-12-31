--- clipboard/ui/menu_history.lua

--- ==============================================================================
--- MODULE: Clipboard History Menu (macOS)
--- DESCRIPTION:
--- Draws the clipboard history's submenu, declared by clipboard_history_menu as
--- on every driver: its switches, its limits, how much room it takes and the row
--- that forgets it. A change applies at once, then is saved; a refused save puts
--- the setting back.
---
--- FEATURES & RATIONALE:
--- 1. Turning the history off is saved before it is applied: applying it forgets
---    every copy, which a refused save could not give back.
--- ==============================================================================

local M = {}

local ConfigKeys = require("settings._generated.keys")
local Dialog = require("core.ui.engine.dialog_util")
local i18n = require("core.i18n.engine.i18n")
local ManifestMenu = require("menu.engine.manifest_menu")
local MenuRows = require("clipboard.engine.menu_rows")
local Owner = require("clipboard.engine.history_owner")
local Settings = require("clipboard.engine.settings")

--- Saves one setting, then applies it.
--- @param ctx table Menu context.
--- @param path string Setting path.
--- @param value boolean|number
--- @return boolean committed
local function commit(ctx, path, value)
	local key = Owner.STATE_KEYS[path]
	local previous = ctx.state[key]
	ctx.state[key] = value
	if ctx.save_prefs() ~= true then
		ctx.state[key] = previous
		return false
	end
	local applied = Owner.apply_state(ctx.state)
	ctx.updateMenu()
	return applied
end

--- Asks, then forgets everything.
--- @param ctx table Menu context.
--- @return boolean forgotten
local function forget(ctx)
	local service = Owner.service()
	if not service then return false end
	local agree = i18n.get("clipboard_history.action.forget")
	if Dialog.block_alert(i18n.get("clipboard_history.title"), i18n.get("clipboard_history.forget_question"), agree,
		i18n.get("button.cancel"), "warning") ~= agree then return false end
	service:forget()
	ctx.updateMenu()
	return true
end

--- Builds the submenu's rows.
--- @param ctx table Menu context (state, save_prefs, updateMenu, state_getters).
--- @return table|nil rows
function M.build(ctx)
	local render_ctx = MenuRows.build(ctx, {
		get = function(path) return Owner.current_values()[Owner.STATE_KEYS[path]] end,
		commit = function(path, value) return commit(ctx, path, value) end,
		translate = i18n.get,
		commands = {
			[ConfigKeys.COMMAND.CLIPBOARD_HISTORY_OPEN] = require("core.ui.engine.window_opener")("clipboard.ui.clipboard_history"),
			[ConfigKeys.COMMAND.CLIPBOARD_HISTORY_FORGET] = function() return forget(ctx) end,
		},
	})
	return ManifestMenu.build("clipboard_history_menu", "Shortcuts", nil, nil, render_ctx, {
		["clipboard_history_usage"] = function()
			local service = Owner.service()
			if not service then return {} end
			return { { label = Settings.usage_text(service:usage(), i18n.format), disabled = true } }
		end,
	})
end

return M
