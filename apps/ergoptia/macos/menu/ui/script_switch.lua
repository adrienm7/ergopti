--- menu/ui/script_switch.lua

--- ==============================================================================
--- MODULE: Script Switch (macOS menu)
--- DESCRIPTION:
--- Flips one on/off setting of the Configuration menu whose owner module is a
--- script choice (_shared/settings/engine/scope/script_choice.lua), and logs
--- what became of it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "menu"

--- Saves the opposite of the current value.
--- @param owner string Module of the setting.
--- @param label string What the log calls it.
--- @return boolean saved False when refused; the setting is then unchanged.
function M.flip(owner, label)
	local setting = require(owner)
	local wanted = not setting.get()
	if not setting.set(wanted) then
		Logger.error(LOG, "%s could not be saved; it is unchanged.", label)
		return false
	end
	Logger.info(LOG, "%s %s.", label, wanted and "enabled" or "disabled")
	return true
end

return M
