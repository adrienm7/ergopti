--- gestures/engine/speech_actions.lua

--- ==============================================================================
--- MODULE: Speech and File View Actions (macOS)
--- DESCRIPTION:
--- Reads the selected text aloud with the system voice, stopped by the same
--- action, starts the dictation of macOS, and shows or hides the hidden files of
--- the Finder.
--- ==============================================================================

local M = {}

local Dictation = require("gestures.adapters.dictation")
local HiddenFiles = require("gestures.adapters.hidden_files")
local I18n = require("core.i18n.engine.i18n")
local Logger = require("core.logger.engine.logger")
local Notifications = require("core.ui.engine.notifications")
local Speech = require("gestures.adapters.speech")

local LOG = "gestures.speech_actions"

--- Tells the user that nothing is selected.
local function nothing_selected()
	Logger.info(LOG, "speak_selection: nothing is selected.")
	Notifications.notify(I18n.get("system_actions.speak_no_selection"))
end

--- Reads the selection aloud, or stops the reading in progress. The text itself
--- is never logged.
--- @param parent string|nil Stable action parent.
--- @return boolean started
function M.speak_selection(parent)
	if Speech.is_speaking() then
		Speech.stop()
		Logger.info(LOG, "speak_selection: the reading was stopped.")
		return true
	end
	return require("shortcuts.engine.actions.text").read_copied_selection(parent, function(text)
		if text:match("^%s*$") then return nothing_selected() end
		if Speech.speak(text) then Logger.info(LOG, "speak_selection: reading %d byte(s).", #text) end
	end, nothing_selected)
end

--- Starts the dictation of macOS where the user types, or ends it.
--- @return boolean started
function M.dictation()
	local started = Dictation.start()
	if started then
		Logger.info(LOG, "dictation: the system's dictation was started or ended.")
	else
		Notifications.notify(I18n.get("system_actions.dictation_unavailable"))
	end
	return started
end

--- Shows the hidden files, or hides them again.
--- @return boolean pressed
function M.hidden_files_toggle()
	local pressed = HiddenFiles.press()
	if not pressed then Logger.error(LOG, "hidden_files_toggle: the Finder's shortcut could not be pressed.") end
	return pressed
end

return M
