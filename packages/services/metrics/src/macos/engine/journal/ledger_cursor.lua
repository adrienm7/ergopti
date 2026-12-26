--- metrics/engine/journal/ledger_cursor.lua

--- ==============================================================================
--- MODULE: Local Ledger Cursor (macOS)
--- DESCRIPTION:
--- Reads from the comments of this device's data.sql how far today.log was
--- consumed, so a cache rebuilt from the ledger does not ingest those lines
--- again.
---
--- FEATURES & RATIONALE:
--- 1. data.sql records byte offsets for every successful ingest batch. Reusing
---    the most recent offset after a cache loss prevents already-ledgered JSONL
---    lines from being assigned fresh ids and counted a second time.
--- ==============================================================================

local M = {}

--- Recognize only standalone producer markers after the last complete batch.
--- User text inside SQL and torn batches cannot authorize a context reset.
--- @param trailing string
--- @return boolean
function M.has_trailing_rollover(trailing)
	local found = false
	for line in trailing:gmatch("[^\n]+") do
		if not line:match("^%s*$") then
			local previous, date = line:match("^%-%- === day rollover (.-) %-%> (%d%d%d%d%-%d%d%-%d%d) ===$")
			if not date or (previous ~= "" and not previous:match("^%d%d%d%d%-%d%d%-%d%d$")) then return false end
			found = true
		end
	end
	return found
end

--- Derive the current today.log cursor from durable local ledger comments.
--- @param ledger string
--- @param complete_offset integer Bytes through the last complete transaction.
--- @return table { offset: integer, date: string|nil, trailing_rollover: boolean }
function M.cursor(ledger, complete_offset)
	local full_ledger = ledger or ""
	local safe_ledger = full_ledger:sub(1, complete_offset or 0)
	-- Day-rollover markers are deliberately written after the final transaction
	-- (they are comments, not SQL statements). Preserve a complete trailing
	-- marker so a newly-created today.log resumes at byte 0; reject any suffix
	-- containing a partial BEGIN/INSERT batch, which is not yet durable.
	local trailing = full_ledger:sub((complete_offset or 0) + 1)
	local trailing_rollover = false
	if trailing:match("^%s*%-%- === day rollover .- %-%> %d%d%d%d%-%d%d%-%d%d ===%s*$") then
		safe_ledger = safe_ledger .. trailing
		trailing_rollover = M.has_trailing_rollover(trailing)
	end
	local offset, date, segment_start = 0, nil, 1
	local pos = 1
	while true do
		local _, e, next_date = safe_ledger:find(
			"%-%- === day rollover .- %-%> (%d%d%d%d%-%d%d%-%d%d) ===", pos)
		if not e then break end
		date = next_date
		segment_start = e + 1
		pos = e + 1
	end

	pos = segment_start
	while true do
		local _, e, batch_ts, _, batch_end = safe_ledger:find(
			"%-%- === ingest batch ([^%(]-) %(offset (%d+) %-%> (%d+),", pos)
		if not e then break end
		offset = tonumber(batch_end) or offset
		if not date then date = batch_ts:match("(%d%d%d%d%-%d%d%-%d%d)") end
		pos = e + 1
	end
	return { offset = offset, date = date, trailing_rollover = trailing_rollover }
end

return M
