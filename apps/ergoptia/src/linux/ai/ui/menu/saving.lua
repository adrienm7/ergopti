--- ai/ui/menu/saving.lua

--- ==============================================================================
--- MODULE: AI Menu Saves (Linux binding)
--- DESCRIPTION:
--- Binds the shared notice of a setting that was not saved to this driver's
--- notifier, for the lists of applications and the agent's rows.
--- ==============================================================================

local M = {}

local SaveNotice = require("settings.engine.save_notice")

--- Runs one write a click asked for, and tells the user when it saved nothing.
--- @param write function () -> true once saved.
--- @return boolean saved
function M.attempt(write)
	return SaveNotice.attempt(write, function(text)
		local send = require("platform.system.notifier").send
		assert(type(send) == "function", "the notifier has no send")
		send(text, { level = "error" })
	end)
end

return M
