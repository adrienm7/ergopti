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
local LedgerVersion = require("metrics.engine.journal.ledger_version")
local Queries = require("metrics.engine.queries")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")

-- Where the store keeps the next number it gives to a row
local NEXT_ID_KEY = require("core.fs.engine.sqlite.event_id_policy").LINUX_CURSOR_KEY

-- Enough of a ledger to hold its header, its first batch marker and row start
local FIRST_ROW_BYTES = 8 * LedgerVersion.HEAD_BYTES

--- Whether a store holds the first row of a file it never recorded writing. A new or
--- lost store does not, and regenerating the file from it would drop rows only the file
--- has, unless a purge explains their absence.
--- @param store table { query_rows }
--- @param fs table { size, read_range }
--- @param path string The file.
--- @return boolean held True too for a file that holds no row; false when it cannot be told.
--- @return boolean|nil lost Whether the store is known not to hold that row.
function M.holds_first_row(store, fs, path)
	-- The first statement follows the header and a batch marker
	local head = fs.read_range(path, 0, math.min(fs.size(path), FIRST_ROW_BYTES))
	if type(head) ~= "string" then return false end
	local name, id, ts = head:match("\nINSERT OR IGNORE INTO ([%w_]+) %b() VALUES %('[^']*', (%d+), '([^']*)'")
	if not name then return true end
	local rows = store.query_rows(string.format("SELECT count(*) FROM %s WHERE id=%s AND ts='%s';", name, id,
		SqliteCommand.escape_literal(ts)))
	return rows ~= nil and rows[1] == "1", rows and rows[1] == "0"
end

--- Moves the rows of a device, and the numbers it will give, above a number.
--- @param device_id string
--- @param columns table M.raw_columns() of the shared schema.
--- @param above integer
--- @return string sql
local function renumber_rows(device_id, columns, above)
	local out = { Queries.render("ledger.open_numbering", "cli_json", { key = NEXT_ID_KEY }),
		Queries.render("ledger.raise_numbering", "cli_json", { key = NEXT_ID_KEY, above = above }) }
	for name in pairs(columns) do
		out[#out + 1] = Queries.render("ledger.set_rows_aside", "cli_json", { table = name, device_id = device_id })
		out[#out + 1] = Queries.render("ledger.raise_rows", "cli_json", { table = name, device_id = device_id, above = above })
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
