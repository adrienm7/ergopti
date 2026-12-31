--- ai/ui/menu/panels/save_notice.lua

--- ==============================================================================
--- MODULE: Notice Of An AI Choice That Was Not Saved (macOS)
--- DESCRIPTION:
--- Tells the user that a choice of the AI menu did not reach the configuration
--- file. Without it, a click that changes nothing reads as a broken menu.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "menu_llm.save_notice"

--- Shows the shared notice of a refused save. The refusal holds whether or not it shows.
function M.show()
	Logger.callback(LOG, "Notice of a choice that was not saved", function()
		local i18n = require("core.i18n.engine.i18n")
		require("settings.engine.publication.save_failure").present(i18n.get, function(message)
			require("core.ui.engine.notifications").notify(i18n.get("common.error_title"), message, "error")
		end)
	end)
end

return M
