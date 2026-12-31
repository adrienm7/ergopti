--- core/lifecycle/engine/reload/pause_handoff.lua

--- ==============================================================================
--- MODULE: Reload Pause Handoff
--- DESCRIPTION:
--- Carries a pause across a reload. A reload starts a fresh Lua state, which is
--- awake: without this record, saving a setting while paused woke the driver.
---
--- FEATURES & RATIONALE:
--- 1. One reload, one record: it is written when the reload commits, taken back
---    when that reload is refused, and consumed by the next complete boot. A
---    quit, a crash or a restart of the computer writes none and starts awake.
--- 2. Consumed first: a record that cannot be removed is not applied, or every
---    later start would be paused.
--- 3. The chords of pause time travel with it: the one that resumes stays the one
---    active when the pause began, whatever the configuration became. They are
---    held before the boot reads the configuration, and a hand-over without
---    usable ones keeps the pause with the configured chords.
--- 4. Same contract as Windows (reload/suspend_handoff.ahk) and Linux
---    (reload/restart_pause.lua): the three replay
---    common/tests/corpus/control/reload_pause_vectors.json and, for the chords,
---    paused_chord_vectors.json beside it.
--- ==============================================================================

local M = {}

local Logger  = require("core.logger.engine.logger")
local LOG     = "pause_handoff"
local Storage = require("core.fs.adapters.storage")

--- Persistent-store key holding the pause the next boot restores.
local PAUSED_KEY = require("core.text._generated.identifiers").macos_host.reload_pause_setting

--- Persistent-store key holding the script chords that answer during that pause.
local CHORDS_KEY = require("core.text._generated.identifiers").macos_host.reload_pause_chords_setting




-- =================================
-- =================================
-- ======= 1/ Public API ===========
-- =================================
-- =================================

--- Forgets the recorded pause, for a reload that did not happen. Silent: the
--- log drain may already have closed the sink.
--- @return boolean forgotten
function M.retract()
	local chords_gone = Storage.delete(CHORDS_KEY) == true
	return Storage.delete(PAUSED_KEY) == true and chords_gone
end

--- Records the pause state the next boot must start in.
--- @param paused boolean The state the user last asked for.
--- @param chords string The chords that answer while paused (`pause_chords_text`).
--- @return boolean recorded
function M.publish(paused, chords)
	if type(paused) ~= "boolean" then error("pause_handoff.publish: paused must be a boolean", 2) end
	-- An awake driver also clears what a successor that never finished its boot left.
	if not paused then return M.retract() end
	if Storage.set(CHORDS_KEY, chords) ~= true then
		Logger.error(LOG, "The script chords of this pause could not be recorded: the configured ones answer after this reload.")
	end
	if Storage.set(PAUSED_KEY, true) == true then return true end
	Logger.error(LOG, "The pause could not be recorded: the driver starts awake after this reload.")
	return false
end

--- Holds the chords of a recorded pause. Called once, before the boot reads the
--- configuration; restore() ends the hold and removes the record.
--- @param controller table Script control (`hold_pause_chords`).
--- @return boolean held
function M.hold_chords(controller)
	local readable, recorded = Storage.read_exact(PAUSED_KEY)
	if not readable or recorded ~= true then return false end
	local chords_readable, chords = Storage.read_exact(CHORDS_KEY)
	-- A driver older than this record carried the pause alone.
	if chords_readable and chords == nil then return false end
	return controller.hold_pause_chords(chords) == true
end

--- Consumes the record and asks for its pause.
--- @param controller table
--- @return boolean restored
local function restore(controller)
	local readable, recorded = Storage.read_exact(PAUSED_KEY)
	if readable and recorded == nil then return false end
	if Storage.delete(CHORDS_KEY) ~= true then
		Logger.warn(LOG, "The script chords recorded before the reload could not be removed; nothing reads them without a pause.")
	end
	if not readable or Storage.delete_exact(PAUSED_KEY) ~= true then
		Logger.error(LOG, "The pause recorded before the reload could not be consumed: the driver stays awake.")
		return false
	end
	if recorded ~= true then
		Logger.error(LOG, "The pause recorded before the reload is unreadable (%s): the driver stays awake.", type(recorded))
		return false
	end
	if controller.is_paused() == true then return true end
	Logger.info(LOG, "Restoring the pause that the reload would otherwise have dropped.")
	-- A refusal is reported to the user by script control itself.
	return controller.pause_all() == true
end

--- Pauses the driver that a reload started from a paused one. Called once, at
--- the end of the boot, so every owner a pause quiesces exists.
--- @param controller table Script control (`is_paused`, `pause_all`, `release_pause_chords`).
--- @return boolean restored True when a recorded pause was requested.
function M.restore(controller)
	local ok, restored = xpcall(restore, debug.traceback, controller)
	-- Whatever became of the pause: chords still held would never be configured again.
	controller.release_pause_chords()
	if not ok then error(restored, 0) end
	return restored
end

return M
