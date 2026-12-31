--- hotstrings/ui/menu/programmatic_hotstrings.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring Menu (Linux Native Ports)
--- DESCRIPTION:
--- Supplies canonical preference receipts, native source actions and the
--- source problem to the shared menu. Factory evaluation belongs only to
--- explicit enable/reload; a source problem is shown on the row, never a dialog.
--- ==============================================================================

local M = {}
local Policy = require("menu.engine.programmable_hotstrings")
local Manifest = require("menu.engine.manifest_menu")
local Preferences = require("hotstrings.engine.matcher.preferences")
local Shell = require("core.process.adapters.shell_runner")
local Prompt = require("core.ui.ui.text_prompt")
local I18n = require("core.i18n.engine.i18n")
local Logger = require("core.logger.engine.shim")
local ENABLED = require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED
local TIME = require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS
local Publication = require("hotstrings.engine.dynamic.menu_publication").new()
local SystemCommands = require("core.process.engine.system_commands")

--- Builds declared controls for the daemon's exact programmable runtime.
--- @param ctx table Menu context with dynamic owner and refresh callback.
--- @return table menu Native renderer output.
function M.build(ctx)
	local native = ctx.dyn_hotstrings
	local function current() return ctx.dyn_hotstrings == native end
	local function get() return Preferences.get(ENABLED), Preferences.get(TIME) end
	local function open()
		if not current() then return false end
		return Shell.run(SystemCommands.path("xdg-open") .. " " .. Shell.quote(native.user_code_source_path()) .. " >/dev/null 2>&1 &") == true
	end
	return Policy.build({ manifest = Manifest, i18n = I18n.get, get = get,
		master = function() return current() and native.is_enabled() == true end,
		set = function(enabled, seconds)
			if not current() then return false end
			local committed = Publication.commit(native, enabled, seconds, function()
				return current() and Preferences.set_many({ [ENABLED] = enabled, [TIME] = seconds }) == true
			end)
			if Publication.pending() then
				Logger.error("programmable_hotstrings", "Native preferences retain failed compensation ownership.")
			end
			return committed
		end,
		changed = function() if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end end,
		open = open,
		reload = function() return current() and native.reload_user_code() == true end,
		create = function() return current() and native.create_user_code_example() == true end,
		problem = function() return current() and native.user_code_problem() or nil end,
		-- Asynchronous: the daemon keeps reading the keyboard, so the emulation
		-- types in the dialog like in any window.
		prompt = function(milliseconds, on_answer)
			return Prompt.ask_async(I18n.get("menu.hotstrings.user_code.title"), I18n.get("menu.hotstrings.delay_prompt"),
				tostring(milliseconds), false, nil, on_answer)
		end,
		refusal = function(message)
			Logger.warn("programmable_hotstrings", "Typed activation delay refused.")
			require("menu.ui.builder.dialogs").show_error(message, I18n.get("dialog.value_check.title"))
		end,
	})
end

return M
