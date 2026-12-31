--- metrics/engine/journal/purge_sources.lua

--- ==============================================================================
--- MODULE: Purge Of The Ledger's Sources (macOS)
--- DESCRIPTION:
--- Removes purged text from every file that could bring it back into data.sql:
--- today.log, the rows set aside, the last batch kept beside the ledger and the
--- stages of the other ledger rewrites.
---
--- FEATURES & RATIONALE:
--- 1. The same shared rule as data.sql decides which lines stay.
--- 2. today.log keeps its size: erased lines are blanked in place, so the offsets
---    the cache and data.sql recorded stay true and the open writer is untouched.
--- ==============================================================================

local M = {}

local Entries = require("metrics.engine.journal.purge_entries")
local Maintenance = require("metrics.engine.maintenance")
local FileSystem = require("core.fs.adapters.file_system")
local LedgerAppend = require("core.fs.adapters.ledger_append")
local LedgerScrub = require("core.fs.adapters.ledger_scrub")
local FilteredRows = require("metrics.engine.journal.filtered_rows")

local SEALED_SUFFIX = ".sealed"

--- Suffixes of the stages the vault seal, the two cleanups of stored rows and the
--- repair of the row numbers write, and of the file that repair keeps for a while.
local OTHER_STAGES = { ".migrating", ".network-names", FilteredRows.STAGE_SUFFIX, ".ids", ".before-repair" }

--- @return table|nil lines { { at, text, stays } }, nil when the file cannot be read.
local function judged_lines(path, purges, zone)
	local content, status = FileSystem.read_with_status(path)
	if status == "absent" then return {} end
	if status ~= "ok" or type(content) ~= "string" then return nil end
	local lines, entries = {}, {}
	for at, text in content:gmatch("()([^\n]+)") do
		if text:find("%S") then
			lines[#lines + 1] = { at = at - 1, text = text }
			entries[#entries + 1] = Entries.journal_line(text, zone)
		end
	end
	local stays = Maintenance.ledger_survivors(entries, purges, false)
	for index, line in ipairs(lines) do line.stays = stays[index] end
	return lines
end

--- Blanks the purged lines of today.log.
local function clean_journal(path, purges, zone)
	local lines = judged_lines(path, purges, zone)
	if not lines then return false end
	local ranges = {}
	for _, line in ipairs(lines) do
		if not line.stays then ranges[#ranges + 1] = { at = line.at, length = #line.text } end
	end
	return #ranges == 0 or LedgerScrub.blank(path, ranges)
end

--- Replaces the rows set aside by those that stay.
local function clean_set_aside(path, purges, zone)
	local lines = judged_lines(path, purges, zone)
	if not lines then return false end
	local kept = {}
	for _, line in ipairs(lines) do
		if line.stays then kept[#kept + 1] = line.text .. "\n" end
	end
	if #kept == #lines then return true end
	return FileSystem.write(path, table.concat(kept)) == true
end

--- @param paths table { today_log_path, data_sql_path }
--- @param purges table Every known tombstone { ts, utc, utc_offset_min }.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return boolean cleaned False when one source keeps its text.
function M.clean(paths, purges, zone)
	local cleaned = clean_journal(paths.today_log_path, purges, zone)
	cleaned = clean_set_aside(paths.today_log_path .. SEALED_SUFFIX, purges, zone) and cleaned
	if LedgerScrub.exists(paths.data_sql_path .. LedgerScrub.JOURNAL_SUFFIX) then
		cleaned = LedgerAppend.retire(paths.data_sql_path) and cleaned
	end
	for _, suffix in ipairs(OTHER_STAGES) do
		cleaned = LedgerScrub.remove(paths.data_sql_path .. suffix) and cleaned
	end
	return cleaned
end

--- The files whose interrupted atomic writes may hold typed text.
--- @param paths table { today_log_path, data_sql_path }
--- @return table targets
function M.rewritten_files(paths)
	return { paths.data_sql_path, paths.today_log_path .. SEALED_SUFFIX,
		paths.data_sql_path .. LedgerScrub.JOURNAL_SUFFIX }
end

return M
