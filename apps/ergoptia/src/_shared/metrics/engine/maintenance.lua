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

--- Whether one readable entry is later than every known purge. A tombstone is,
--- as long as no known purge is newer than it.
local function outlives(entry, purges, linux)
	for _, purge in ipairs(purges) do
		if entry.tombstone then
			if purge.utc > entry.tombstone.utc then return false end
		elseif not (entry.ts > purge_instant(purge, entry.utc_offset_min, linux)) then
			return false
		end
	end
	return true
end

--- Calls visit(entry, item_index, entry_index) for every entry in append order;
--- entry_index is nil for one that stands outside a batch.
local function each_entry(items, visit)
	for index, item in ipairs(items) do
		if item.batch then
			for position, entry in ipairs(item.entries) do visit(entry, index, position) end
		elseif not item.rollover then
			visit(item, index, nil)
		end
	end
end

--- What of one device's data.sql stays when a purge rewrites it, beside the
--- heading and schema lines, which always stay:
---   * a row stays when it is later than every known purge, this device's and
---     those replayed from others;
---   * of the file's own tombstones, only the newest stays;
---   * an entry that cannot be parsed stays only when the last readable entry
---     before it is later than every known purge; with none before it, it goes;
---   * a batch stays with its surviving entries and is dropped when none stays,
---     except the last one written, the newest consumed position, which stays
---     even empty: offsets restart each day in some files, so no offset ranks them;
---   * a day rollover marker stays when the batch after it stays, or none follows.
--- @param items table File order: a batch { batch = { from, to }, entries },
---   a marker { rollover = true }, or an entry standing alone. An entry is
---   { ts, utc_offset_min|nil } for a row, { tombstone = { ts, utc } } for a
---   tombstone, or { unparsable = true }.
--- @param purges table Every known tombstone { ts, utc, utc_offset_min|nil }.
--- @param linux boolean Whether the file's device is registered as Linux.
--- @return table stays One answer per item: a boolean, or { batch, entries } for a batch.
function M.ledger_survivors(items, purges, linux)
	assert(type(items) == "table" and type(purges) == "table", "a rewrite needs items and purges")
	local newest, position_item
	each_entry(items, function(entry)
		if entry.tombstone and (not newest or entry.tombstone.utc >= newest.tombstone.utc) then newest = entry end
	end)
	local stays = {}
	for index, item in ipairs(items) do
		if item.batch then
			stays[index] = { batch = false, entries = {} }
			position_item = index
		end
	end
	local readable
	each_entry(items, function(entry, index, position)
		local kept
		if entry.tombstone then
			kept, readable = entry == newest, entry
		elseif entry.unparsable then
			kept = readable ~= nil and outlives(readable, purges, linux)
		else
			kept, readable = outlives(entry, purges, linux), entry
		end
		if position then
			stays[index].entries[position] = kept
			if kept then stays[index].batch = true end
		else
			stays[index] = kept
		end
	end)
	if position_item then stays[position_item].batch = true end
	local following = true
	for index = #items, 1, -1 do
		if items[index].batch then following = stays[index].batch
		elseif items[index].rollover then stays[index] = following end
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
