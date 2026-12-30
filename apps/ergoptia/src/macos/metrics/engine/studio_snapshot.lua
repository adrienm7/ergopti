--- metrics/engine/studio_snapshot.lua

--- ==============================================================================
--- MODULE: Ergopti Studio Saved Read (macOS)
--- DESCRIPTION:
--- The file ports of Ergopti Studio's saved « My typing » read: the last
--- complete projection of db.sqlite, kept beside it in the keystats cache
--- folder (common/metrics/engine/view/studio_ngrams.lua owns its format,
--- path and use).
---
--- FEATURES & RATIONALE:
--- 1. Atomic: the FileSystem port publishes a staged copy, so a failed save
---    leaves the previous read whole.
--- 2. Classified reads: an unreadable file is a failure, never an absence, so
---    a broken saved read is logged rather than silently skipped.
--- 3. Retired by the metrics purge and the dashboard cache reset, through
---    retire(): the Studio never shows at once what the user deleted.
--- ==============================================================================

local M = {}

--- The file-system owner, resolved at each call: the keystats log manager
--- retires the saved read during its own init, and binding the owner then
--- would freeze whichever adapter was current for the rest of the session.
--- @return table FileSystem The current core.fs.adapters.file_system owner.
local function file_system()
	return require("core.fs.adapters.file_system")
end

--- The snapshot ports studio_ngrams.read takes.
--- @return table { read = function(path) -> content, status, write = function(path, text) -> boolean }.
function M.ports()
	local FileSystem = file_system()
	local Admission = require("metrics.engine.save_admission")
	local generation = Admission.generation()
	return {
		read = function(path)
			local content, status = FileSystem.read_with_status(path)
			return content, status
		end,
		-- A read taken before a purge, or while the metrics are off, saves nothing
		write = function(path, text)
			return Admission.may_save(generation) and FileSystem.write(path, text) == true
		end,
	}
end

-- How many times statistics were erased while this process ran.
local _erasures = 0

--- A number that changes each time statistics are erased: whoever keeps something
--- read from them (dictionary/engine/statistics_words.lua) then drops it.
--- @return integer
function M.erasures()
	return _erasures
end

--- Removes the saved read of a store.
--- @param store_path string|nil db.sqlite; nil while keystats never started (nothing saved).
--- @return boolean retired True when no saved read remains.
function M.retire(store_path)
	_erasures = _erasures + 1
	if store_path == nil then return true end
	return require("metrics.engine.view.studio_ngrams").retire_snapshot(store_path, file_system().delete)
end

return M
