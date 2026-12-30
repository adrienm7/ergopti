--- common/settings/engine/save_notice.lua

--- ==============================================================================
--- MODULE: Notice of a Setting That Was Not Saved (Shared)
--- DESCRIPTION:
--- A click in a menu whose write is refused leaves the menu as it was, which looks
--- like a click that missed. This module writes, and tells the user once when
--- nothing was saved.
---
--- FEATURES & RATIONALE:
--- 1. The writer already names a setting the file spells twice: that notice says
---    more than this one, so this one stays silent for the same refusal.
--- 2. The driver gives the port that shows a notice; a port that fails changes
---    nothing to the answer.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local LOG = "settings.save_notice"

--- Runs one write a user asked for, and tells them when it saved nothing.
--- @param write function () -> true once saved.
--- @param notify function (text) Shows a notice of an error.
--- @return boolean saved
function M.attempt(write, notify)
	local Writer = require("core.text.engine.toml_codec.writer")
	-- An older receipt says nothing of this click.
	Writer.take_case_twin_notice()
	if write() == true then return true end
	if Writer.take_case_twin_notice() == nil then
		local ok, err = pcall(function()
			notify(require("core.i18n.engine.i18n").get("dialog.personal_info.save_failed_title"))
		end)
		if not ok then Logger.warn(LOG, "The notice of an unsaved setting failed: %s.", tostring(err)) end
	end
	return false
end

return M
