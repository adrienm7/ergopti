--- settings/ui/save_notice.lua

--- ==============================================================================
--- MODULE: Unsaved Setting Notice (macOS)
--- DESCRIPTION:
--- Tells the user that a setting could not be saved and was put back. The menu
--- wraps its one preferences transaction in it, so no setting is ever undone
--- without a word.
---
--- FEATURES & RATIONALE:
--- 1. One Notice Per Failure: some menus report their own failed action, right
---    after the save refused it. The notice therefore waits for the end of the
---    current event and stays silent when one of them has spoken.
--- ==============================================================================

local M = {}

local hs = hs
local Logger = require("core.logger.engine.logger")
local SaveFailure = require("settings.engine.publication.save_failure")

local LOG = "settings.save_notice"

-- The timers of refusals not told yet: a timer nobody holds is collected.
local _waiting = {}

--- Shows the shared « could not be saved » text as an error notification. For an
--- owner that saves outside the preferences transaction, such as the remap engine.
function M.tell()
	local I18n = require("core.i18n.engine.i18n")
	local called, detail = pcall(SaveFailure.present, I18n.get, function(text)
		local sent, reason = require("core.ui.engine.notifications").notify(I18n.get("common.error_title"), text, "error")
		if sent ~= true then error(tostring(reason), 0) end
	end)
	if not called then Logger.error(LOG, "The notice of an unsaved setting failed: %s.", tostring(detail)) end
end

--- Tells one refusal at the end of the current event, unless a menu does first.
local function tell_unless_told()
	local before, key = SaveFailure.reported(), {}
	local armed, timer = pcall(hs.timer.doAfter, 0, function()
		_waiting[key] = nil
		if SaveFailure.reported() == before then M.tell() end
	end)
	if armed and timer then _waiting[key] = timer else M.tell() end
end

--- Wraps a save so that each refusal is told.
--- @param save function Returns exact true on commitment.
--- @return function save The same save, with the same results.
function M.telling(save)
	if type(save) ~= "function" then error("a told save needs its save function", 2) end
	return function(...)
		local committed, detail = save(...)
		if committed ~= true then tell_unless_told() end
		return committed, detail
	end
end

return M
