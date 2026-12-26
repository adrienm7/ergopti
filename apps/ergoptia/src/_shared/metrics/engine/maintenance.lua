--- _shared/metrics/engine/maintenance.lua

--- ==============================================================================
--- MODULE: Dashboard Export and Purge (shared)
--- DESCRIPTION:
--- The values the metrics dashboard's Export and Purge share on macOS and
--- Linux: the tombstone row a Purge appends to the owning writer's ledger, the
--- name of an Export copy, and the folder it lands in. Windows renders the same
--- values in metrics/engine/journal/maintenance.ahk; both are checked against
--- _shared/tests/corpus/keystats/metrics_maintenance_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. A Purge is one events_system row (action 'metrics_purge'): every importer
---    already admits that table, and _shared/metrics/data/db/purge_schema.sql applies it
---    in SQLite while any ledger replays, so a sibling device never brings a
---    purged row back (maintainer decision 2026-11-06).
--- 2. The tombstone's ts is local time with milliseconds, as macOS and Windows
---    stamp their rows; Linux stamps its rows in UTC, so the tombstone carries
---    its UTC instant too and the triggers compare a Linux row with that one.
--- 3. A Purge also erases the typed text from data.sql (maintainer decision
---    2026-12-26): each device rewrites its own file, keeping what
---    M.ledger_survivors keeps. Replayed by
---    _shared/tests/corpus/keystats/purge_rewrite_vectors.json.
--- 4. An Export is a VACUUM INTO copy (query export.vacuum_into) taken by the
---    owning writer once its flush settles, into the user's Downloads folder.
--- ==============================================================================

local M = {}

local LocalTime = require("metrics.engine.local_time")





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- The events_system action of a purge tombstone (purge_schema.sql).
M.TOMBSTONE_ACTION = "metrics_purge"

--- The two dashboard operations a writer accepts.
M.KINDS = { export = true, purge = true }

--- Prefix and extension of an Export copy.
M.EXPORT_PREFIX = "ergopti-metrics-"
M.EXPORT_EXTENSION = ".sqlite"





-- ===========================
-- ===========================
-- ======= 2/ Helpers ========
-- ===========================
-- ===========================

--- Builds the tombstone row of a purge taken at one wall-clock instant.
--- @param epoch number Seconds since the Unix epoch, fraction included.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return table { ts, date, action, metadata = { utc } } for events_system.
function M.tombstone(epoch, zone)
	assert(type(epoch) == "number" and epoch >= 0, "a purge tombstone needs a wall-clock instant")
	local seconds = math.floor(epoch)
	local millis = string.format(".%03d", math.floor((epoch - seconds) * 1000))
	local here = LocalTime.local_fields(seconds, zone)
	local date = string.format("%04d-%02d-%02d", here.year, here.month, here.day)
	return {
		ts = date .. string.format(" %02d:%02d:%02d", here.hour, here.min, here.sec) .. millis,
		date = date,
		action = M.TOMBSTONE_ACTION,
		-- With its milliseconds: a row of the same second stamped in UTC with
		-- milliseconds (macOS, maintainer decision KMD-1) still precedes it.
		metadata = { utc = LocalTime.utc_ts(seconds) .. millis },
	}
end

--- The instant a purge holds one row against, as purge_schema.sql computes it:
--- a row in UTC is held against the tombstone's UTC instant, an older one in
--- local time against the tombstone's local time (maintainer decision KMD-1).
--- @param purge table { ts, utc, utc_offset_min|nil } of one tombstone.
--- @param row_offset integer|nil The row's utc_offset_min.
--- @param linux boolean Whether the row's device is registered as Linux.
--- @return string instant A row whose ts is not later than this is erased.
local function purge_instant(purge, row_offset, linux)
	assert(type(purge) == "table" and type(purge.ts) == "string" and type(purge.utc) == "string",
		"a purge needs its local and UTC instants")
	if row_offset ~= nil or linux then return purge.utc end
	if purge.utc_offset_min ~= nil then return LocalTime.local_ts(purge.ts, purge.utc_offset_min) end
	return purge.ts
end

--- Which entries of one device's data.sql stay when a purge rewrites it, beside
--- the heading and schema lines, which always stay:
---   * a row stays when it is later than every known purge, this device's and
---     those replayed from others;
---   * of the file's own tombstones, only the newest stays;
---   * an entry that cannot be parsed counts as old text before that tombstone,
---     and stays after it. A file without one keeps no such entry.
--- @param entries table File order: { ts, utc_offset_min|nil } for a row,
---   { tombstone = { ts, utc } } for a tombstone, { unparsable = true }.
--- @param purges table Every known tombstone { ts, utc, utc_offset_min|nil }.
--- @param linux boolean Whether the file's device is registered as Linux.
--- @return table stays One boolean per entry.
function M.ledger_survivors(entries, purges, linux)
	assert(type(entries) == "table" and type(purges) == "table", "a rewrite needs entries and purges")
	local newest
	for index, entry in ipairs(entries) do
		if entry.tombstone and (not newest or entry.tombstone.utc >= entries[newest].tombstone.utc) then newest = index end
	end
	local stays = {}
	for index, entry in ipairs(entries) do
		if entry.tombstone then
			stays[index] = index == newest
		elseif entry.unparsable then
			stays[index] = newest ~= nil and index > newest
		else
			local later = true
			for _, purge in ipairs(purges) do
				if not (entry.ts > purge_instant(purge, entry.utc_offset_min, linux)) then later = false end
			end
			stays[index] = later
		end
	end
	return stays
end

--- Names the Export copy taken at one instant, in local time.
--- @param epoch number Seconds since the Unix epoch.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return string file name
function M.export_file_name(epoch, zone)
	assert(type(epoch) == "number" and epoch >= 0, "an export name needs a wall-clock instant")
	local here = LocalTime.local_fields(epoch, zone)
	return M.EXPORT_PREFIX .. string.format("%04d-%02d-%02d_%02d-%02d-%02d", here.year, here.month, here.day,
		here.hour, here.min, here.sec) .. M.EXPORT_EXTENSION
end

--- Resolves the folder an Export lands in: XDG_DOWNLOAD_DIR when the session
--- declares it, else the Downloads folder of the home directory.
--- @param getenv function Environment reader (os.getenv).
--- @return string|nil folder, string|nil reason
function M.downloads_dir(getenv)
	assert(type(getenv) == "function", "the Downloads folder needs an environment reader")
	local declared = getenv("XDG_DOWNLOAD_DIR")
	if type(declared) == "string" and declared ~= "" then return declared end
	local home = getenv("HOME")
	if type(home) ~= "string" or home == "" then return nil, "HOME is not set" end
	return home .. "/Downloads"
end

return M
