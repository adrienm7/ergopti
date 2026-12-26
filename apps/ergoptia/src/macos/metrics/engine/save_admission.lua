--- metrics/engine/save_admission.lua

--- ==============================================================================
--- MODULE: Snapshot Save Admission (macOS)
--- DESCRIPTION:
--- Decides whether a build may still save a copy of the typing history: not
--- once a purge followed its read, and not while the metrics are off.
--- ==============================================================================

local M = {}

local _purges = 0
local _off = false

--- @return integer generation Ticket a build takes before it reads the store.
function M.generation() return _purges end

--- Invalidates every ticket taken so far.
function M.note_purge() _purges = _purges + 1 end

--- @param off boolean True once the metrics are switched off.
function M.set_off(off) _off = off == true end

--- @param generation integer|nil Ticket of the build that wants to save.
--- @return boolean admitted
function M.may_save(generation)
	return not _off and (generation == nil or generation == _purges)
end

return M
