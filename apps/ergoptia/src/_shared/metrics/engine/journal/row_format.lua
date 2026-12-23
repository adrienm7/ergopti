--- _shared/metrics/engine/journal/row_format.lua

--- ==============================================================================
--- MODULE: Ledger Row Format (Shared)
--- DESCRIPTION:
--- The one rule that cuts the typing ledger into events_typing rows, and the
--- compact metadata each keystroke of a row carries. The macOS and Linux
--- drivers call it; the Windows driver reads the same catalog through
--- windows/_generated/ledger_rows.ahk and replays the same corpus
--- (_shared/tests/corpus/keystats/ledger_row_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. Each driver used to cut rows its own way: Windows every 200 ms flush,
---    macOS at every space and punctuation mark, Linux at every 5 s tick. A
---    data.sql row costs about 300 bytes of SQL around its keystrokes, so the
---    cut decided the ledger's size: about 400 bytes a keystroke on Windows.
--- 2. A row closes on what breaks the typing context: a boundary marker
---    (Enter, Tab, Esc, navigation, function keys), a context change, a full
---    row, or a silence of idle_cut_ms. The silence is measured between two
---    keystrokes, never against a timer, so a late timer cannot cut a row a
---    punctual one would have kept whole.
--- 3. A row is dated by its first keystroke. Windows used to stamp a row when
---    it was written, up to one idle cut after its last key: a line typed just
---    before midnight landed on the next day. A key of another local day opens
---    a new row, so no row counts keys of two days.
--- 4. The metadata keeps only what a reader uses (s, st, kc, sk, erase), and
---    only when it says something: a false flag, a repeated character or a
---    repeated delay is not written. Readers treat a missing key as its
---    default, so rows of format 1, written with every key, still read.
--- ==============================================================================

local Data = require("metrics.engine.journal.row_format_data")

local M = {}

--- Format of the rows this rule writes. Format 1 rows carry every meta key.
M.FORMAT_VERSION = Data.format_version

--- A keystroke after this much silence opens a new row.
M.IDLE_CUT_MS = Data.idle_cut_ms

--- A row closes once it holds this many keystrokes.
M.MAX_EVENTS = Data.max_events

--- The bound the corpus holds a row's events_json to, in bytes a keystroke.
M.MAX_EVENTS_JSON_BYTES_PER_KEYSTROKE = Data.max_events_json_bytes_per_keystroke




-- =================================
-- =================================
-- ======= 1/ Segmentation =========
-- =================================
-- =================================

--- The marker a raw control character is recorded as.
--- Linux receives Enter and Tab as "\n" and "\t"; Windows and macOS record
--- them as markers, so the ledger holds one spelling.
--- @param token string The character or marker about to be recorded.
--- @return string token The token the ledger stores.
function M.canonical_token(token)
	return Data.control_tokens[token] or token
end

--- Whether a recorded token closes the row it ends.
--- @param token string A recorded token.
--- @return boolean closes
function M.closes_row(token)
	return Data.boundary_markers[M.canonical_token(token)] == true
end

--- Whether a row holding this many keystrokes is full.
--- @param count number Keystrokes in the open row.
--- @return boolean full
function M.is_full(count)
	assert(type(count) == "number" and count >= 0, "row_format.is_full: count must be a non-negative number")
	return count >= M.MAX_EVENTS
end

--- Whether a keystroke arriving after this silence, or on another local day than
--- the open row's first one, opens a new row.
--- @param open_count number Keystrokes already in the open row.
--- @param gap_ms number|nil Milliseconds since that row's last keystroke.
--- @param row_day string|nil Local day (YYYY-MM-DD) of the row's first keystroke.
--- @param key_day string|nil Local day of the arriving keystroke.
--- @return boolean cut
function M.cuts_before(open_count, gap_ms, row_day, key_day)
	if type(open_count) ~= "number" or open_count <= 0 then return false end
	if row_day ~= key_day then return true end
	return type(gap_ms) == "number" and gap_ms >= M.IDLE_CUT_MS
end

--- Whether a row whose last keystroke (or, without one, whose opening) was
--- this long ago may be closed by a timer.
--- @param idle_ms number|nil Milliseconds since then.
--- @return boolean due
function M.is_idle(idle_ms)
	return type(idle_ms) == "number" and idle_ms >= M.IDLE_CUT_MS
end

--- Cuts a sequence of keystrokes into rows by the shared rule and dates them.
--- @param keys table Array of { token = string, gap_ms = number, context = string|nil,
---   at = string|nil "YYYY-MM-DD HH:MM:SS.mmm", the local time of the keystroke }.
--- @return table sizes The number of keystrokes in each row, in order.
--- @return table dates The timestamp of each row, "" when its key has no `at`.
function M.segment(keys)
	assert(type(keys) == "table", "row_format.segment: keys must be an array")
	local sizes, dates, open, context, opened_at = {}, {}, 0, nil, nil
	local function close()
		if open > 0 then sizes[#sizes + 1], dates[#dates + 1] = open, opened_at or "" end
		open = 0
	end
	local function day(at) return at and at:sub(1, 10) end
	for index, key in ipairs(keys) do
		assert(type(key.token) == "string", "row_format.segment: key " .. index .. " has no token")
		if open > 0 and (key.context ~= context
			or M.cuts_before(open, key.gap_ms, day(opened_at), day(key.at))) then close() end
		if open == 0 then opened_at = key.at end
		context = key.context
		open = open + 1
		if M.closes_row(key.token) or M.is_full(open) then close() end
	end
	close()
	return sizes, dates
end




-- =================================
-- =================================
-- ======= 2/ Keystroke metadata ===
-- =================================
-- =================================

--- Whether a metadata value says a keystroke is synthetic.
local function is_synthetic(value)
	return value == true or value == 1
end

--- Reduces a keystroke's metadata to the compact schema.
--- Keeps s = 1 and st only on a synthetic keystroke, kc and sk when they are
--- non-negative integers (macOS key code 0 is the A key), and erase = 0 when
--- present; drops everything else.
--- @param meta table|nil The metadata a driver built.
--- @return table compact A new table, empty for a plain typed key.
function M.compact_meta(meta)
	local out = {}
	if type(meta) ~= "table" then return out end
	if is_synthetic(meta.s) then
		out.s = 1
		if type(meta.st) == "string" and meta.st ~= "" then out.st = meta.st end
	end
	for _, name in ipairs({ "kc", "sk" }) do
		local code = meta[name]
		if type(code) == "number" and code >= 0 and code == math.floor(code) then out[name] = code end
	end
	if meta.erase == 0 or meta.erase == false then out.erase = 0 end
	return out
end

--- Lists the metadata keys outside the compact schema, for tests and guards.
--- @param meta table The metadata of one recorded keystroke.
--- @return table unknown Sorted names of the keys the schema does not hold.
function M.unknown_meta_keys(meta)
	local unknown = {}
	if type(meta) ~= "table" then return unknown end
	for key in pairs(meta) do
		if not Data.meta_keys[key] then unknown[#unknown + 1] = tostring(key) end
	end
	table.sort(unknown)
	return unknown
end

return M
