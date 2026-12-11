--- core/network/proxy_override.lua

--- ==============================================================================
--- MODULE: Proxy Override Row (Linux)
--- DESCRIPTION:
--- Debug > proxy for downloads: runs the shared edit flow
--- (core/network/engine/proxy_override.lua) over this driver's dialogs and settings store.
--- The proxy policy binding (core/network/engine/proxy_policy.lua) reads the stored value at
--- every route decision, so a change applies to the next download.
--- ==============================================================================

local M = {}

local Dialogs = require("menu.ui.builder.dialogs")
local I18n = require("core.i18n.engine.i18n")
local Logger = require("core.logger.engine.shim")
local Storage = require("core.fs.adapters.storage")
local Binding = require("core.network.engine.proxy_policy")
local Override = require("core.network.engine.proxy_override")

local LOG = "core.network.proxy_override"

--- Opens the dialog and stores a valid answer.
--- @return boolean saved
function M.run()
	local setting, err = Binding.override_setting()
	if not setting then
		Logger.error(LOG, "The proxy override row cannot open: %s.", tostring(err))
		return false
	end
	local receipt
	return Override.edit(setting, {
		get = function(key)
			local value
			value, receipt = Storage.capture_string_edit(key)
			return value, receipt ~= nil
		end,
		set = function(_, value) return Storage.commit_string_edit(receipt, value) end,
		-- Asynchronous: the daemon keeps reading the keyboard, so the emulation
		-- types the relay address in the dialog like in any window.
		prompt = function(title, text, initial, on_answer)
			return Dialogs.prompt_text_async(title, text, initial, on_answer)
		end,
		error = function(title, text) Dialogs.show_error(text, title) end,
		info = function(title, text) Dialogs.show_info(title, text) end,
		t = function(key) return I18n.get(key) end,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
	})
end

return M
