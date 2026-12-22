--- hotstrings/adapters/reminder_notice.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Notice (Hammerspoon)
--- DESCRIPTION:
--- The line naming the trigger of a text typed by hand, as the transient
--- hs.alert banner the keep-awake end uses.
---
--- FEATURES & RATIONALE:
--- 1. Its own surface: the typing tooltip leaves at the next key, before the
---    line can be read, and Notification Center would store the typed text.
--- 2. One line at a time: a new one closes the previous one.
--- 3. A banner has no accessibility element, so VoiceOver is told the line.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local SystemA11y = require("core.ui.adapters.system_accessibility")

local LOG = "hotstrings.reminder_notice"

-- The banner last drawn; closing one that already left does nothing.
local _alert_id = nil

--- Shows the line.
--- @param text string The translated line.
--- @param seconds number How long it stays.
--- @return boolean shown
function M.show(text, seconds)
	assert(type(text) == "string" and text ~= "", "reminder notice: no text")
	if _alert_id ~= nil then
		local closed, detail = pcall(hs.alert.closeSpecific, _alert_id, 0)
		if not closed then Logger.warn(LOG, "The previous reminder could not be closed: %s.", tostring(detail)) end
	end
	local shown, id = pcall(hs.alert.show, text, seconds)
	_alert_id = shown and id or nil
	if not shown then
		Logger.error(LOG, "The reminder could not be drawn: %s.", tostring(id))
		return false
	end
	SystemA11y.announce_event(text)
	return true
end

return M
