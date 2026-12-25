--- gestures/adapters/speech.lua

--- ==============================================================================
--- MODULE: System Voice (macOS)
--- DESCRIPTION:
--- Speaks a text with the voice the user chose in the system settings, and stops
--- it. One synthesizer is kept: collected while it talks, it would fall silent,
--- and a second one would talk over the first.
--- ==============================================================================

local M = {}

local hs = hs
local Logger = require("core.logger.engine.logger")

local LOG = "gestures.speech"

-- The synthesizer, created by the first reading.
local synthesizer = nil

--- Whether a text is being spoken.
--- @return boolean
function M.is_speaking()
	return synthesizer ~= nil and synthesizer:isSpeaking() == true
end

--- Stops the text being spoken.
function M.stop()
	if synthesizer then synthesizer:stop() end
end

--- Speaks a text; the call returns at once.
--- @param text string
--- @return boolean started
function M.speak(text)
	synthesizer = synthesizer or hs.speech.new()
	if not synthesizer then
		Logger.error(LOG, "macOS offers no voice.")
		return false
	end
	if not synthesizer:speak(text) then
		Logger.error(LOG, "The system voice refused the text.")
		return false
	end
	return true
end

return M
