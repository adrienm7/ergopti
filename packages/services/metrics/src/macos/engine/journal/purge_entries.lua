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

--- A purge as the rule compares it. One whose local time or offset is damaged still counts:
--- its UTC instant stands for it, where no local time would stop every rewrite.
--- @param ts string Its local time.
--- @param utc string Its UTC instant.
--- @param offset integer|nil Its utc_offset_min.
--- @return table purge { ts, utc, utc_offset_min }
function M.purge(ts, utc, offset)
	if offset ~= nil and not (LocalTime.valid_offset(offset) and LocalTime.local_ts(ts, offset)) then ts, offset = utc, nil end
	return { ts = ts, utc = utc, utc_offset_min = offset }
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
	if type(ts) ~= "string" then return UNPARSABLE end
	if name ~= "events_system" or text("action") ~= Maintenance.TOMBSTONE_ACTION then
		return { ts = ts, utc_offset_min = offset }
	end
	local meta = decode(text("metadata_json"))
	if not meta or type(meta.utc) ~= "string" then return UNPARSABLE end
	local purge = M.purge(ts, meta.utc, offset)
	return { tombstone = purge }, purge
end

--- A journal line stamps local time; its row would be stored in UTC with the
--- offset of that instant, which is what the rule compares.
--- @param line string One line of today.log or of the rows set aside.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return table entry
--- @return table|nil purge { ts, utc, utc_offset_min } when it is a tombstone.
function M.journal_line(line, zone)
	local row = decode(line)
	if not row or type(row.timestamp) ~= "string" then return UNPARSABLE end
	local ok, ts, offset = pcall(LocalTime.from_local, row.timestamp, zone)
	if not ok or type(ts) ~= "string" then return UNPARSABLE end
	if row.action == Maintenance.TOMBSTONE_ACTION and type(row.utc) == "string" then
		local purge = { ts = ts, utc = row.utc, utc_offset_min = offset }
		return { tombstone = purge }, purge
	end
	return { ts = ts, utc_offset_min = offset }
end

return M
