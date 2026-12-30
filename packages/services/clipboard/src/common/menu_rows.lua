--- _shared/clipboard/engine/menu_rows.lua

--- ==============================================================================
--- MODULE: Clipboard History Menu Rows
--- DESCRIPTION:
--- What each row of « Historique du presse-papiers » shows and does, on macOS and
--- Linux alike. The manifest's clipboard_history_menu decides the rows and their
--- order; a driver gives its way to read and to save a setting.
---
--- FEATURES & RATIONALE:
--- 1. One wiring: which setting a command changes is written here once, so the two
---    drivers cannot give the same row two meanings.
--- 2. A switch is named by the manifest's own description, never a second time.
--- ==============================================================================

local M = {}

local COMMAND = require("settings.engine.keys").COMMAND
local ConfigKeys = require("settings.engine.keys")
local Manifest = require("menu.engine.manifest_reader")
local Tables = require("core.text.engine.table_util")

local SWITCHES = { ConfigKeys.KEY.CLIPBOARD_HISTORY_ENABLED, ConfigKeys.KEY.CLIPBOARD_PRIVATE_WINDOWS,
	ConfigKeys.KEY.CLIPBOARD_PICTURES_ENABLED, ConfigKeys.KEY.CLIPBOARD_CLEAN_LINKS }

--- Each command that chooses the value of a limit, with that limit.
M.WIRING = {
	{ id = COMMAND.CLIPBOARD_DAYS, setting = ConfigKeys.KEY.CLIPBOARD_DAYS },
	{ id = COMMAND.CLIPBOARD_MOST, setting = ConfigKeys.KEY.CLIPBOARD_MOST },
	{ id = COMMAND.CLIPBOARD_LONGEST, setting = ConfigKeys.KEY.CLIPBOARD_LONGEST },
	{ id = COMMAND.CLIPBOARD_HEAVIEST, setting = ConfigKeys.KEY.CLIPBOARD_HEAVIEST },
	{ id = COMMAND.CLIPBOARD_CODE_MINUTES, setting = ConfigKeys.KEY.CLIPBOARD_CODE_MINUTES },
	{ id = COMMAND.CLIPBOARD_SENSITIVE_MINUTES, setting = ConfigKeys.KEY.CLIPBOARD_SENSITIVE_MINUTES },
	{ id = COMMAND.CLIPBOARD_PICTURES_MOST, setting = ConfigKeys.KEY.CLIPBOARD_PICTURES_MOST },
	{ id = COMMAND.CLIPBOARD_PICTURES_DAYS, setting = ConfigKeys.KEY.CLIPBOARD_PICTURES_DAYS },
	{ id = COMMAND.CLIPBOARD_PICTURE_MEGABYTES, setting = ConfigKeys.KEY.CLIPBOARD_PICTURE_MEGABYTES },
	{ id = COMMAND.CLIPBOARD_PICTURES_MEGABYTES, setting = ConfigKeys.KEY.CLIPBOARD_PICTURES_MEGABYTES },
}

local PORTS = { "get", "commit", "translate" }

--- Completes a menu context with the rows of the clipboard history.
--- @param ctx table The driver's menu context, left as it is.
--- @param ports table { get(key) -> value, commit(key, value) -> saved,
---   translate(locale key) -> text, turned(label, on)|nil told of a switch the
---   user turned, commands = what the driver does itself, by command }
--- @return table ctx What the manifest's renderer reads.
function M.build(ctx, ports)
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("The clipboard history menu needs « " .. name .. " ».", 2) end
	end
	local built = Tables.shallow_copy(ctx)
	built.commands, built.state_getters, built.feature_rows = Tables.shallow_copy(ctx.commands or {}), Tables.shallow_copy(ctx.state_getters or {}), {}
	for id, run in pairs(ports.commands) do built.commands[id] = run end
	for _, wire in ipairs(M.WIRING) do
		local key = wire.setting
		built.commands[wire.id] = function(value) return ports.commit(key, value) end
		built.state_getters[key] = function() return ports.get(key) end
	end
	for _, key in ipairs(SWITCHES) do
		built.feature_rows[key] = function()
			local on = ports.get(key) == true
			local label = ports.translate(Manifest.find_entry_by_path(key).description_key)
			return { label = label, checked = on, action = function()
				if not ports.commit(key, not on) then return false end
				if ports.turned then ports.turned(label, not on) end
				return true
			end }
		end
	end
	return built
end

return M
