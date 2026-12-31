--- hotstrings/ui/menu/programmatic_hotstrings.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring Menu (macOS Native Ports)
--- DESCRIPTION:
--- Supplies the delay prompt, exact runtime preferences, editor opening and the
--- source problem to the shared programmable-source menu. Opening a source
--- never creates or loads it; a source problem is shown on the row, never a dialog.
--- ==============================================================================

local M = {}
local Policy = require("menu.engine.programmable_hotstrings")
local Manifest = require("menu.engine.manifest_menu")
local Dialog = require("core.ui.engine.dialog_util")
local Shell = require("core.process.adapters.shell_runner")
local I18n = require("core.i18n.engine.i18n")
local User = require("hotstrings.engine.dynamic")
local Logger = require("core.logger.engine.logger")
local Features = require("menu.engine.manifest_reader")
local Publication = require("hotstrings.engine.dynamic.menu_publication").new()

--- Builds declared rows around the currently owned menu state.
--- @param ctx table Menu state, exact preference save and refresh ports.
--- @return table menu Native menu rows.
function M.build(ctx)
	local function open()
		return Shell.run("/usr/bin/open", { "-e", User.user_code_source_path() }) == true
	end
	local function get()
		local enabled, seconds = ctx.state.dynamichotstrings_user_code_enabled,
			ctx.state.dynamichotstrings_user_code_time_activation_seconds
		if enabled == nil then enabled = Features.default_for(require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED) end
		if seconds == nil then seconds = Features.default_for(require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS) end
		return enabled, seconds
	end
	return Policy.build({ manifest = Manifest, i18n = I18n.get, get = get,
		master = function() return ctx.keymap.is_group_enabled("dynamichotstrings") == true end,
		set = function(enabled, seconds)
			local old_enabled, old_seconds = ctx.state.dynamichotstrings_user_code_enabled,
				ctx.state.dynamichotstrings_user_code_time_activation_seconds
			local committed = Publication.commit(User, enabled, seconds, function()
				ctx.state.dynamichotstrings_user_code_enabled = enabled
				ctx.state.dynamichotstrings_user_code_time_activation_seconds = seconds
				local called, saved = pcall(ctx.save_prefs)
				if called and saved == true then return true end
				ctx.state.dynamichotstrings_user_code_enabled = old_enabled
				ctx.state.dynamichotstrings_user_code_time_activation_seconds = old_seconds
				return false
			end)
			if Publication.pending() then
				Logger.error("programmable_hotstrings", "Native preferences retain failed compensation ownership.")
			end
			return committed
		end,
		changed = function() ctx.updateMenu() end,
		open = open, reload = User.reload_user_code, create = User.create_user_code_example,
		problem = User.user_code_problem,
		-- A modal dialog: the continuation runs before it returns.
		prompt = function(milliseconds, on_answer)
			local button, value = Dialog.text_prompt(I18n.get("menu.hotstrings.user_code.title"),
				I18n.get("menu.hotstrings.delay_prompt"), tostring(milliseconds), I18n.get("common.ok"), I18n.get("common.cancel"))
			on_answer(button == I18n.get("common.ok") and value or nil)
			return true
		end,
		refusal = function(message)
			Logger.warn("programmable_hotstrings", "Typed activation delay refused.")
			pcall(Dialog.block_alert, I18n.get("dialog.value_check.title"), message, I18n.get("common.ok"))
		end,
	})
end

return M
