--- metrics/engine/journal/purge_offline.lua

--- ==============================================================================
--- MODULE: Purge While The Metrics Are Off (macOS)
--- DESCRIPTION:
--- With the metrics off no writer runs, yet a recorded purge, this Mac's or
--- another device's, must still erase the old text of this Mac's data.sql. The
--- tombstones are read from the ledgers and journals of every device folder.
---
--- FEATURES & RATIONALE:
--- 1. No device identity is created and no replay state or consumed position is
---    written: the cache only has a pending replay sent back to its start.
--- 2. A pass that covered the files as they are is recorded, so the next start
---    reads nothing again. A purge the cache records as covered is not erased,
---    nor told to the safety copy, a second time.
--- 3. The safety copy a purge left behind is followed until it is refreshed
---    (purge_copy.lua).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Scheduler = require("core.events.timer_scheduler")
local Dir = require("core.fs.engine.dir")
local FileSystem = require("core.fs.adapters.file_system")
local LedgerScrub = require("core.fs.adapters.ledger_scrub")
local PurgeCopy = require("metrics.engine.journal.purge_copy")

local LOG = "keystats.purge_offline"

--- Records, in the cache root, the files a finished pass covered.
local COVERED_FILE = require("metrics.engine.maintenance").TOMBSTONE_ACTION .. "_covered"

local OFFLINE_SLICE_GAP_SEC = require("core.timing.engine.timings").sec("keystats", "purge_rewrite_slice_gap_ms")

-- The pass in flight, or nil
local _job = nil

-- The parsing and rewriting modules are loaded once there is a file to read: a
-- start of an empty folder needs none of them.
local function entries() return require("metrics.engine.journal.purge_entries") end
local function purge_ledger() return require("metrics.engine.journal.purge_ledger") end

local function now_ms() return Scheduler.now_ns() / 1e6 end

--- Tells the files apart from a later state of them.
local function signature_of(files)
	local parts = {}
	for index, file in ipairs(files) do parts[index] = file.name .. "=" .. file.signature end
	return table.concat(parts, "\n")
end

--- Lists every device's ledger and journal.
--- @return table files { { path, name, journal, signature } }
local function device_files(metrics_dir)
	local root = metrics_dir:gsub("/?$", "/") .. "by_device/"
	local files = {}
	local names = Dir.try_entries_quiet(root)
	table.sort(names)
	for _, name in ipairs(names) do
		if name ~= "." and name ~= ".." then
			for _, file in ipairs({ "data.sql", "today.log" }) do
				local path = root .. name .. "/" .. file
				local signature = LedgerScrub.signature(path)
				if signature then
					files[#files + 1] = { path = path, name = name .. "/" .. file, journal = file == "today.log",
						signature = signature }
				end
			end
		end
	end
	return files
end

local function note_journal(job, path)
	local content, status = FileSystem.read_with_status(path)
	if status ~= "ok" then return status == "absent" end
	local zone = require("core.timing.host_zone")
	for line in content:gmatch("[^\n]+") do
		local _, purge = entries().journal_line(line, zone)
		if purge then job.purges[#job.purges + 1] = purge end
	end
	return true
end

--- Follows what the safety copy is still owed. This Mac's paths are asked once.
local function follow_copy(job)
	PurgeCopy.follow(function()
		job.paths = job.paths or job.local_paths(job.metrics_dir, job.cache_dir)
		return job.paths
	end)
end

--- Records the files as this pass leaves them. Another device's stay as they were
--- read: a purge that arrived since is read by the next start.
local function record(job)
	for _, file in ipairs(job.files) do
		if job.paths and (file.path == job.paths.data_sql_path or file.path == job.paths.today_log_path) then
			file.signature = LedgerScrub.signature(file.path) or ""
		end
	end
	if FileSystem.write(job.covered, signature_of(job.files)) ~= true then
		Logger.debug(LOG, "The pass could not be recorded; the next start repeats it.")
	end
	follow_copy(job)
end

--- Whether a rewrite made with the metrics on already covered every purge.
local function is_covered(job)
	local covered = false
	LedgerScrub.with_database(job.paths.sqlite_path, function(db) covered = purge_ledger().covers(db, job.purges) end)
	return covered
end

--- Hands the gathered purges to the rewrite of this device's ledger.
local function rewrite(job)
	-- Asked only now: a start with no recorded purge needs no device identity
	local paths = job.local_paths(job.metrics_dir, job.cache_dir)
	if not paths then return end
	job.paths = paths
	if is_covered(job) then return record(job) end
	local head = require("core.fs.adapters.file_head").read(paths.data_sql_path,
		require("metrics.engine.journal.ledger_version").HEAD_BYTES)
	local refusal = head and require("metrics.engine.journal.ledger_version").refusal(head)
	if refusal then
		Logger.error(LOG, "The local data.sql is left alone: %s.", refusal)
		return
	end
	-- A batch a stop left half appended is finished first: it may hold old text
	if not require("core.fs.adapters.ledger_append").recover(paths.data_sql_path, "", paths.today_log_path) then
		Logger.error(LOG, "A pending append keeps the history file from being purged; the next start retries.")
		return
	end
	-- An interrupted atomic write may have left the old text beside its file
	local PrivateCopies = require("metrics.adapters.private_copies")
	for _, target in ipairs(require("metrics.engine.journal.purge_sources").rewritten_files(paths)) do
		if not PrivateCopies.remove_interrupted_write(target) then
			Logger.error(LOG, "A half-written copy of the typing history could not be removed.")
			return
		end
	end
	PurgeCopy.set_closed_cache(paths)
	purge_ledger().rewrite({ paths = paths, is_idle = function() return true end, settled = function() end,
		record = function() record(job) end,
		cache = function(change) return LedgerScrub.with_database(paths.sqlite_path, change) end,
	}, job.purges)
end

--- Reads one bounded slice of the next file.
--- @return boolean more
local function gather(job)
	local file = job.files[job.index]
	if not file then
		if #job.purges == 0 then record(job) else rewrite(job) end
		return false
	end
	if file.journal then
		if not note_journal(job, file.path) then error("a journal could not be read", 0) end
		job.index = job.index + 1
		return true
	end
	job.reader = job.reader or require("metrics.engine.journal.purge_rewrite").tombstones({ now_ms = now_ms,
		budget_ms = require("metrics.engine.privacy.vault_data").migration.slice_budget_ms,
		files = require("core.fs.adapters.ledger_rewrite_files").new(file.path, function() return true end) })
	local status, purges = job.reader.step()
	if status == "failed" then error("a ledger could not be read", 0) end
	if status == "done" then
		for _, purge in ipairs(purges) do job.purges[#job.purges + 1] = purge end
		job.reader, job.index = nil, job.index + 1
	end
	return true
end

local function run_slice()
	local job = _job
	if not job then return end
	local ran, more = pcall(gather, job)
	if not ran then
		-- The message may quote what it was reading
		Logger.error(LOG, "The recorded purges could not be read; the next start retries.")
		_job = nil
		return
	end
	if not more then
		_job = nil
		return
	end
	local handle, committed = Scheduler.after(OFFLINE_SLICE_GAP_SEC, run_slice)
	if committed == true then job.handle = handle
	else
		if handle ~= nil then Scheduler.cancel(handle) end
		_job = nil
	end
end

--- Stops the pass, before a writer takes the files.
function M.cancel()
	PurgeCopy.stop()
	if _job then
		if _job.handle then Scheduler.cancel(_job.handle) end
		_job = nil
	end
	local loaded = package.loaded["metrics.engine.journal.purge_ledger"]
	if loaded then loaded.cancel() end
end

--- Starts a pass over a metrics folder no writer owns.
--- @param metrics_dir string
--- @param cache_dir string The metrics cache root.
--- @param local_paths function The log manager's local_paths.
function M.start(metrics_dir, cache_dir, local_paths)
	M.cancel()
	local files = device_files(metrics_dir)
	if #files == 0 then return end
	local covered = cache_dir:gsub("/?$", "/") .. COVERED_FILE
	local recorded, status = FileSystem.read_with_status(covered)
	local job = { files = files, index = 1, purges = {}, metrics_dir = metrics_dir, cache_dir = cache_dir,
		local_paths = local_paths, covered = covered }
	if status == "ok" and recorded == signature_of(files) then return follow_copy(job) end
	_job = job
	run_slice()
end

return M
