--- metrics/engine/journal/purge_entries.lua

--- ==============================================================================
--- MODULE: Entries A Purge Judges (macOS)
--- DESCRIPTION:
--- Turns one statement of data.sql, or one line of the journal files, into the
--- entry the shared purge rule reads (metrics.engine.maintenance,
--- ledger_survivors): a row's stored instant, a tombstone, or unparsable.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local LocalTime = require("metrics.engine.local_time")
local Maintenance = require("metrics.engine.maintenance")
local LedgerRewrite = require("metrics.engine.journal.ledger_rewrite")
local SqliteLiteral = require("core.fs.engine.sqlite.literal")

local UNPARSABLE = { unparsable = true }

--- @param text any JSON text.
--- @return table|nil decoded Nil when it is no object.
local function decode(text)
	local ok, value = pcall(Json.decode, text)
	return ok and type(value) == "table" and value or nil
end

--- A purge as the rule compares it, and as purge_schema.sql does. Of its two times, one
--- that is damaged leaves the other to stand for it: a text that is no time sorts after
--- every date and would erase the whole history.
--- @param ts any Its ts.
--- @param utc any Its UTC instant.
--- @param offset integer|nil Its utc_offset_min.
--- @return table|nil purge { ts, utc, utc_offset_min }, nil when it tells no time.
function M.purge(ts, utc, offset)
	if not LocalTime.is_time(utc) then utc = ts end
	if not LocalTime.is_time(utc) then return nil end
	if not LocalTime.is_time(ts) or (offset ~= nil and not LocalTime.valid_offset(offset)) then ts, offset = utc, nil end
	return { ts = ts, utc = utc, utc_offset_min = offset }
end

--- @return table entry
--- @return table|nil purge
local function tombstone(purge)
	if not purge then return UNPARSABLE end
	return { tombstone = purge }, purge
end

--- @param sql string One complete statement of data.sql.
--- @return table entry
--- @return table|nil purge { ts, utc, utc_offset_min } when it is a tombstone.
function M.statement(sql)
	local name, literal = LedgerRewrite.insert_row(sql)
	if not name or name:sub(1, 7) ~= "events_" then return UNPARSABLE end
	local function text(column)
		local value = literal(column)
		return value and value ~= "NULL" and SqliteLiteral.decode(value) or nil
	end
	local ts, offset = text("ts"), tonumber(literal("utc_offset_min"))
	if name == "events_system" and text("action") == Maintenance.TOMBSTONE_ACTION then
		local meta = decode(text("metadata_json"))
		return tombstone(M.purge(ts, meta and meta.utc, offset))
	end
	if type(ts) ~= "string" then return UNPARSABLE end
	return { ts = ts, utc_offset_min = offset }
end

--- A journal line stamps local time; its row would be stored in UTC with the
--- offset of that instant, which is what the rule compares.
--- @param line string One line of today.log or of the rows set aside.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return table entry
--- @return table|nil purge { ts, utc, utc_offset_min } when it is a tombstone.
function M.journal_line(line, zone)
	local row = decode(line)
	if not row then return UNPARSABLE end
	local ok, ts, offset = pcall(LocalTime.from_local, row.timestamp, zone)
	if row.action == Maintenance.TOMBSTONE_ACTION then
		-- A day that does not exist is moved to one that does, months away
		if not (ok and LocalTime.is_time(row.timestamp)) then ts, offset = nil, nil end
		return tombstone(M.purge(ts, row.utc, offset))
	end
	if not ok or type(ts) ~= "string" then return UNPARSABLE end
	return { ts = ts, utc_offset_min = offset }
end

return M
