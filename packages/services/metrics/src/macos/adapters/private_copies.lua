--- metrics/adapters/private_copies.lua

--- ==============================================================================
--- MODULE: Private Copies of the Typing History (macOS)
--- DESCRIPTION:
--- The files that hold typed words or usage history beside the store: the two
--- dashboards' saved snapshots, the Studio's saved read, the files a killed
--- process left half written, and the kept copies of an older cache.
---
--- FEATURES & RATIONALE:
--- 1. One owner: a purge removes them all at once, whether or not the page that
---    asked for it is still open, and a start removes what a kill left behind.
--- 2. A purge that cannot remove a file tries it again while the metrics run, and
---    leaves a marker beside the store: the next start removes it, so purged data
---    is not painted again.
--- 3. A build that read the store before a purge may not save its result, and
---    nothing is saved while the metrics are off.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "keystats.private_copies"

local ENOENT_ERROR_CODE = 2

local PENDING_SUFFIX = ".purge-pending"

local Admission = require("metrics.engine.save_admission")

--- db.sqlite of the store opened in this session, or nil.
local _store = nil

--- What the last purge could not remove: functions answering whether it is gone.
local _held = {}





-- ==========================
-- ==========================
-- ======= 1/ Paths =========
-- ==========================
-- ==========================

local function temporary()
	return ((os.getenv("TMPDIR") or "/tmp/"):gsub("/?$", "/"))
end

--- @return string path Typing dashboard snapshot; it is staged in path .. ".partial".
function M.typing_path() return temporary() .. "ergopti_metrics_typing_cache.json" end

--- @return string path Applications dashboard snapshot.
function M.apps_path() return temporary() .. "ergopti_metrics_apps_cache_v3.json" end





-- ====================================
-- ====================================
-- ======= 2/ Saving Admission ========
-- ====================================
-- ====================================

M.generation = Admission.generation
M.may_save = Admission.may_save
M.set_off = Admission.set_off





-- =============================
-- =============================
-- ======= 3/ Removal ==========
-- =============================
-- =============================

--- Removes one path; absence counts as removed.
--- @param path string
--- @return boolean removed
local function remove_path(path)
	local ok, removed, _, code = pcall(os.remove, path)
	return ok and (removed == true or code == ENOENT_ERROR_CODE)
end

--- Removes what an interrupted atomic write left beside its target: a lock
--- folder holding the payload (core.fs.adapters.file_system).
--- @param target string The file that was being replaced.
--- @return boolean removed
local function remove_staging(target)
	local directory, name = target:match("^(.*)/([^/]+)$")
	local prefix = name .. ".tmp."
	local Dir = require("core.fs.engine.dir")
	local removed = true
	local names, listed = Dir.try_entries_quiet(directory)
	for _, entry in ipairs(names) do
		if entry:sub(1, #prefix) == prefix then
			local path = directory .. "/" .. entry
			if hs.fs.attributes(path, "mode") == "directory" then
				for _, held in ipairs((Dir.try_entries_quiet(path))) do
					if held ~= "." and held ~= ".." then remove_path(path .. "/" .. held) end
				end
			end
			removed = remove_path(path) and removed
		end
	end
	-- A folder that is not there holds no staging file
	return removed and (listed or hs.fs.attributes(directory, "mode") ~= "directory")
end

--- @return boolean removed
local function remove_half_written()
	local removed = remove_path(M.typing_path() .. ".partial")
	if _store ~= nil then
		removed = remove_staging(require("metrics.engine.view.studio_ngrams").snapshot_path(_store)) and removed
	end
	return removed
end

--- Removes what a killed process left half written. The process that wrote
--- them is gone: only one instance runs.
--- @return boolean removed
function M.remove_leftovers()
	local removed = remove_half_written()
	if not removed then Logger.error(LOG, "A half-written copy of the typing history could not be removed.") end
	return removed
end

--- Removes every copy of the history a purge just made stale.
--- @param store_path string db.sqlite.
--- @param kept table Paths of kept copies of an older cache.
--- @return boolean removed False when a file remains; retry_purged() and the next
---   start try it again.
function M.forget_purged(store_path, kept)
	Admission.note_purge()
	_store, _held = store_path, {}
	local function attempt(remove)
		if not remove() then _held[#_held + 1] = remove end
	end
	attempt(remove_half_written)
	for _, path in ipairs({ M.typing_path(), M.apps_path(), table.unpack(kept) }) do
		attempt(function() return remove_path(path) end)
	end
	attempt(function() return require("metrics.engine.studio_snapshot").retire(store_path) end)
	local removed = #_held == 0
	local marker = store_path and store_path .. PENDING_SUFFIX
	if removed then
		if marker then remove_path(marker) end
	elseif marker then
		local opened, file = pcall(io.open, marker, "w")
		if opened and file then file:close()
		else Logger.error(LOG, "The pending removal of the purged copies could not be recorded.") end
		Logger.error(LOG, "A copy of the purged history could not be removed yet; it is tried again.")
	else
		Logger.error(LOG, "A copy of the purged history could not be removed.")
	end
	return removed
end

--- Tries again what the last purge could not remove, and nothing saved since.
--- Cheap when nothing is left.
function M.retry_purged()
	if #_held == 0 then return end
	local held = {}
	for _, remove in ipairs(_held) do
		if not remove() then held[#held + 1] = remove end
	end
	_held = held
	if #held > 0 then return end
	if _store then remove_path(_store .. PENDING_SUFFIX) end
	Logger.info(LOG, "Every copy of the purged history is removed.")
end

--- Removes what an interrupted write of one file left: for a file only this
--- thread writes, at any time it is not being written.
--- @param target string
--- @return boolean removed
function M.remove_interrupted_write(target) return remove_staging(target) end

--- At a start: removes the leftovers, and what a purge could not remove.
--- @param store_path string db.sqlite.
--- @param kept table Paths of kept copies of an older cache.
--- @param rewritten table Files of this computer whose interrupted writes hold
---        typed text or usage and that nothing reads back. Only at a start,
---        before the ledger begins: later the staging may be the one in use.
function M.start(store_path, kept, rewritten)
	Admission.set_off(false)
	_store = store_path
	for _, target in ipairs(rewritten or {}) do
		if not remove_staging(target) then
			Logger.error(LOG, "A half-written copy of the typing history could not be removed.")
		end
	end
	local opened, marker = pcall(io.open, store_path .. PENDING_SUFFIX, "r")
	if opened and marker then
		marker:close()
		M.forget_purged(store_path, kept)
		return
	end
	M.remove_leftovers()
end

return M
