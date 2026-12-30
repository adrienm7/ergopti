--- _shared/metrics/engine/journal/ledger_version.lua

--- ==============================================================================
--- MODULE: Ledger Version (Shared)
--- DESCRIPTION:
--- The version of data.sql, the metrics journal a device appends to and its
--- siblings replay: the header that states it, and the admission every reader
--- and writer asks before it touches a ledger. The Windows driver mirrors it in
--- metrics/engine/journal/ledger_version.ahk.
---
--- FEATURES & RATIONALE:
--- 1. The header named a version from the first release, but nothing read it. A
---    ledger of a newer app reached the older one of another device as rows
---    with unknown columns: refused at some byte, or half applied, with a
---    message that never said what to do.
--- 2. A newer ledger is refused whole and left as it is: the user updates the
---    app, and the next pass reads it from its first byte.
--- 3. A ledger without a version is version 1, the only one that could omit it.
--- ==============================================================================

local Data = require("metrics.engine.journal.row_format_data")
local Timings = require("core.timing.engine.timings")

local M = {}

--- Version of the ledgers this app writes, and the newest it reads.
M.VERSION = Data.ledger_version

--- Bytes that always hold the header's first line ([limits] ledger_head_bytes).
M.HEAD_BYTES = Timings.count("limits", "ledger_head_bytes")

--- The first lines of a new ledger.
--- @param device_id string Device id.
--- @return string header
function M.header(device_id)
	return string.format("-- ergopti metrics — device %s — schema_version %d\n"
		.. "-- This file is APPEND-ONLY. Do not edit by hand.\n"
		.. "-- The keystats replays its content into db.sqlite at startup.\n"
		.. "PRAGMA foreign_keys = OFF;\n", device_id, M.VERSION)
end

--- The version a ledger states.
--- @param head string Its first bytes, HEAD_BYTES of them or the whole file.
--- @return integer version
function M.of(head)
	-- Windows starts its files with a byte-order mark.
	local line = head:gsub("^\239\187\191", ""):match("^%-%- ergopti metrics[^\n]*")
	return line and tonumber(line:match(" schema_version (%d+)%s*$")) or 1
end

--- Why this app must leave a ledger alone.
--- @param head string Its first bytes, HEAD_BYTES of them or the whole file.
--- @return string|nil reason Nil for a ledger this app reads.
function M.refusal(head)
	local version = M.of(head)
	if version <= M.VERSION then return nil end
	return string.format("its ledger has version %d and this app reads up to version %d; update the app", version, M.VERSION)
end

return M
