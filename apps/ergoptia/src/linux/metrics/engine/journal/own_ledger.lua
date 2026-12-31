--- metrics/engine/journal/own_ledger.lua

--- ==============================================================================
--- MODULE: This Device's Ledger Read Back (Linux)
--- DESCRIPTION:
--- A store that lost its rows takes them back from this device's own data.sql,
--- through the proof, the grammar and the slices of the other devices' ledgers.
--- 
--- FEATURES & RATIONALE:
--- 1. The rows recorded since the loss get numbers above the file's in the first
---    slice, with the mark that says the reading is under way: a stop at any point
---    resumes, and no row hides another.
--- 2. The counts of the file's rows are added to theirs once, in the transaction
---    that removes the mark.
--- ==============================================================================

local M = {}

local LedgerEnd = require("metrics.engine.journal.ledger_end")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")

-- Where the store keeps the next number it gives to a row
local NEXT_ID_KEY = require("core.fs.engine.sqlite.event_id_policy").LINUX_CURSOR_KEY

--- Moves the rows of a device, and the numbers it will give, above a number.
--- @param device_id string
--- @param columns table M.raw_columns() of the shared schema.
--- @param above integer
--- @return string sql
local function renumber_rows(device_id, columns, above)
	local owner = "device_id='" .. SqliteCommand.escape_literal(device_id) .. "'"
	local out = { string.format("INSERT OR IGNORE INTO meta (key, value) VALUES ('%s', '1');", NEXT_ID_KEY),
		string.format("UPDATE meta SET value=CAST(value AS INTEGER)+%.0f WHERE key='%s';", above, NEXT_ID_KEY) }
	for name in pairs(columns) do
		-- Through negative numbers: no row may take the number of one not moved yet
		out[#out + 1] = string.format("UPDATE %s SET id=-id WHERE %s;", name, owner)
		out[#out + 1] = string.format("UPDATE %s SET id=%.0f-id WHERE %s;", name, above, owner)
	end
	return table.concat(out, "\n")
end

--- Reads one slice. The caller keeps the exporter away from the file until "done".
--- @param steps table The importer's own steps: { mark_of, watermark, warn_once, import_slice,
---   rebuild, proof, columns, read(path) -> read_range of that file, step_bytes }.
--- @param device_id string This device's id.
--- @param path string Its data.sql.
--- @param stat table|nil That file's state.
--- @param identity table This device's identity.
--- @return string state "more", "done" or "failed".
function M.restore(steps, device_id, path, stat, identity)
	local mark, offset, digest = steps.mark_of(device_id), steps.watermark(device_id)
	if not stat or mark == nil or not offset then return "failed" end
	local own = { up_to = mark, opening = "" }
	if not mark then
		local last = LedgerEnd.last_row_id(stat.size, steps.read(path), steps.step_bytes())
		if not last then
			steps.warn_once(device_id, "no batch states its last row")
			return "failed"
		end
		own.up_to, own.opening = string.format("%.0f", last), renumber_rows(device_id, steps.columns, last)
		offset, digest = 0, nil
	end
	local state = steps.proof.prove(device_id, path, stat, offset, digest)
	if state == "replay" then
		-- The file changed since: its rows already here are ignored by their numbers
		offset, state = 0, steps.proof.restart(device_id, path, stat)
	end
	if state ~= "proved" then return state end
	local slice = steps.import_slice(device_id, path, stat, offset, identity, false, own)
	if slice ~= "idle" then return slice end
	return steps.rebuild(device_id) == "rebuilt" and "done" or "failed"
end

return M
