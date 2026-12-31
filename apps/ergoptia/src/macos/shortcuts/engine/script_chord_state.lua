--- shortcuts/engine/script_chord_state.lua

--- ==============================================================================
--- MODULE: Script Chord State (macOS)
--- DESCRIPTION:
--- The action of each script-management chord and the submenu's switch: those a
--- press runs now, and those that wait for the driver to resume.
---
--- FEATURES & RATIONALE:
--- 1. An empty configuration's values answer until the menu applies the user's.
--- 2. What the menu chose while the driver was paused or between pause states
---    (the maintainer's decision of 2026-11-14) is saved at once and applied when
---    the resume settles, so the chord that resumes stays the one active when the
---    pause started.
--- 3. The same holds across a reload: the chords of pause time travel as text and
---    are held from the start of the boot until its pause is restored.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local LOG = "script_chord_state"
local ScriptChords = require("keyboard.engine.layers.script_chords")


-- What M.new builds: `_actions` and `_on` are the chords a press is judged by,
-- `_waiting_actions` and `_waiting_on` those that wait for the resume (nil when
-- untouched), `_held` is true from the boot that a reload started while paused
-- until its pause is restored.
local Chords = {}
Chords.__index = Chords

--- Builds the chords of one script control.
--- @param catalogue table keyboard/engine/layers/script_chord_catalogue.lua.
--- @param is_action function Whether an action id is one this build runs.
--- @return table chords
function M.new(catalogue, is_action)
	return setmetatable({ _catalogue = catalogue, _is_action = is_action, _held = false }, Chords)
end

--- The chords that answer now.
--- @return table actions Slot id -> action (live table).
--- @return boolean chords_on
function Chords:current()
	if self._actions == nil then self._actions, self._on = self._catalogue.defaults() end
	return self._actions, self._on
end

--- The chords the user chose, waiting ones included.
--- @return table actions Detached copy.
--- @return boolean chords_on
function Chords:chosen()
	local copy = {}
	for slot, action in pairs((self:current())) do copy[slot] = action end
	for slot, action in pairs(self._waiting_actions or {}) do copy[slot] = action end
	if self._waiting_on ~= nil then return copy, self._waiting_on end
	return copy, self._on
end

--- Changes one slot's action.
--- @param slot string
--- @param action string
--- @param wait boolean Whether the change waits for the resume.
function Chords:set_action(slot, action, wait)
	if wait then
		self._waiting_actions = self._waiting_actions or {}
		self._waiting_actions[slot] = action
	else
		self:current()[slot] = action
	end
end

--- Changes the switch.
--- @param on boolean
--- @param wait boolean Whether the change waits for the resume.
function Chords:set_on(on, wait)
	self:current()
	if wait then self._waiting_on = on else self._on = on end
end

--- Applies what waits.
--- @return boolean changed False when nothing waited.
function Chords:settle()
	if self._waiting_actions == nil and self._waiting_on == nil then return false end
	self._actions, self._on = self:chosen()
	self._waiting_actions, self._waiting_on = nil, nil
	return true
end

--- The chords that answer now, as a reload carries them.
--- @return string text
function Chords:text()
	return ScriptChords.pause_text(self._catalogue.get(), self:current())
end

--- Starts with the chords of the pause a reload carries. Called before the
--- configuration and the Karabiner rules: both would arm the chords of the
--- configuration, which may have moved while paused.
--- @param text string What text() wrote.
--- @return boolean taken
function Chords:hold(text)
	local ok, carried, on = pcall(ScriptChords.read_pause_text, self._catalogue.get(), text, self._is_action)
	if not ok then
		Logger.error(LOG, "The script chords of pause time could not be restored (%s); the configured chords answer.",
			tostring(carried))
		return false
	end
	self._waiting_actions, self._waiting_on = self:chosen()
	self._actions, self._on, self._held = carried, on, true
	Logger.info(LOG, "Script chords of pause time restored after a reload while paused.")
	return true
end

--- Whether a carried pause still has to be restored.
--- @return boolean
function Chords:is_held() return self._held end

--- Ends the hold.
function Chords:release() self._held = false end

return M
