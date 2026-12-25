--- metrics/engine/journal/rotation.lua

--- ==============================================================================
--- MODULE: Keystats Log Rotation
--- DESCRIPTION:
--- Manages the today.log hot-path file: appending JSONL events and performing
--- daily rollovers. Also owns the tail-read logic that the ingest tick uses to
--- consume new lines from today.log without re-reading already-processed bytes.
---
--- HOT PATH NOTE:
--- M.append_log() is called on every keystroke. It must never block on SQLite.
--- It reuses one unbuffered append handle and accepts a line only after write
--- reports its documented success value.
---
--- DAY ROLLOVER:
--- M.day_rollover() is called at midnight by the keystats init watchdog. It
--- drains remaining today.log lines into the ingest pipeline, appends a marker
--- comment to data.sql, and resets the tail offset so tomorrow starts fresh.
---
--- DEPENDENCIES:
--- - lib.logger (project-wide logger).
--- - hs.json.
--- ==============================================================================

local M = {}

local json = require("hs.json")
local LedgerAppend = require("core.fs.adapters.ledger_append")
local JournalSeal = require("metrics.engine.journal.seal")
local SetAside = require("metrics.engine.journal.set_aside")
local TextCipher = require("metrics.engine.privacy.text_cipher")

local Logger = require("core.logger.engine.logger")
local LOG    = "keystats.rotation"





-- ===============================
-- ===============================
-- ======= 1/ Module State =======
-- ===============================
-- ===============================

--- Maximum JSONL lines consumed per ingest tick.
local INGEST_BATCH_LINES = 5000


--- Tail-read outcomes. Only READ_STATUS_EOF authorizes destructive rollover;
--- an empty entry list alone is never proof that the journal was fully read.
M.READ_STATUS_BATCH  = "batch"
M.READ_STATUS_EOF    = "eof"
M.READ_STATUS_FAILED = "failed"

--- POSIX errno returned by io.open() when today.log does not exist. It is an
--- empty-journal state only when no writer or committed watermark contradicts it.
local ENOENT_ERROR_CODE = 2

--- Shared state injected by M.init().
local _state = nil

--- Resolved path bundle injected by M.init().
local _paths = nil

--- Sealed rows the closed vault cannot open (set_aside.lua); set by init().
local _set_aside = nil

--- Watermark (byte offset) of the today.log bytes already consumed by ingest.
--- Persisted to meta.today_log_offset so a crash mid-cycle does not duplicate.
local _today_log_offset = 0

--- The calendar date ("YYYY-MM-DD") to which _today_log_offset belongs.
local _today_log_date = nil

--- Whether M.init has been called.
local _initialized = false
local _recovery_turn_bytes = nil  -- Refused-write bytes re-verified per deferred retry turn; set by init().

--- Persistent append handle for today.log — opened once in M.init() and reused
--- across every M.append_log() call so the hot path never pays open()/close().
local _log_handle = nil

--- Startup framing for bytes left by a previous process.
local _append_boundary_required = false

--- Exact end established by startup inspection and acknowledged writes only.
local _append_end = nil

--- Original FILE, serialized bytes and entry retained until one append settles.
--- The cooperating writer and rollover owner cannot replace this pending stream.
local _pending_append = nil

--- Diagnostic callbacks cannot reenter and settle one append twice.
local _append_active = false
local _missing_path = false

--- Fences the exact old stream until durable rollover and native cleanup settle.
local _pending_rollover = nil





-- ===================================
-- ===================================
-- ======= 2/ Guards and Utils =======
-- ===================================
-- ===================================

--- Guards public functions against being called before M.init().
local function _require_init(func_name)
	if not _initialized then
		Logger.error(LOG, "'%s' called before M.init() — module non-functional.", func_name)
		return false
	end
	return true
end

--- Report whether M.init() has already completed.
--- Callers MUST use this instead of probing for the presence of an accessor
--- function (e.g. `not Rotation.get_offset`) to infer initialisation: every
--- module function is defined at require time and is therefore truthy whether
--- or not init ran, so such a probe is a constant that silently never fires.
--- @return boolean True once M.init() has completed.
function M.is_initialized()
	return _initialized
end

--- Returns today's "YYYY-MM-DD" date string.
local function _today()
	return os.date("%Y-%m-%d")
end

--- Returns a "%Y-%m-%d HH:MM:SS.mmm" timestamp string (local time).
-- Single-sourced in metrics/engine/journal/timestamp.lua so the seconds and the .mmm
-- fraction share one wall clock (F-L1).
local _now_ts = require("metrics.engine.journal.timestamp").now_ts





-- =====================================================
-- =====================================================
-- ======= 3/ Offset accessors (for log_manager) =======
-- =====================================================
-- =====================================================

--- Return the current tail-read watermark.
--- @return integer Byte offset.
function M.get_offset()
	return _today_log_offset
end

--- Return the calendar date the current offset belongs to.
--- @return string|nil "YYYY-MM-DD" or nil if not yet set.
function M.get_date()
	return _today_log_date
end

--- Persist both offset and date after a successful ingest cycle.
--- @param offset integer New byte offset past consumed lines.
--- @param date   string  The date string for the consumed lines.
function M.set_offset(offset, date)
	_today_log_offset = offset
	_today_log_date   = date
end





-- ==================================================================
-- ==================================================================
-- ======= 4/ today.log Append (hot path — no SQLite touches) =======
-- ==================================================================
-- ==================================================================

--- Refuse an append without surrendering its original stream or exact receipt.
--- @param stage string Fixed operation name for diagnostics.
--- @return boolean Always false; the FIFO must retain its current operation.
local function _refuse_append(stage)
	Logger.error(LOG, "Cannot append to today.log: %s failed; original append remains pending.", stage)
	return false
end

--- Opens today.log in unbuffered append/update mode. With stdio buffering disabled,
--- file:write() is the only ambiguous persistence boundary: a successful return
--- means the complete line reached the OS, while nil/throw retains a possibly
--- partial line for exact prefix verification before retry. A later flush cannot add a second
--- uncertainty window because there is no userspace buffer left to flush.
--- @return boolean opened True only when a configured handle is published.
local function _open_append_handle()
	local open_ok, handle_or_err, open_detail = pcall(io.open,
		_paths.today_log_path, "a+")
	if not open_ok or handle_or_err == nil then
		Logger.error(LOG, "Cannot open today.log for append (%s).",
			tostring(open_detail or handle_or_err))
		return false
	end

	local setvbuf_ok, configured_or_err, config_detail = pcall(
		handle_or_err.setvbuf, handle_or_err, "no")
	if not setvbuf_ok or configured_or_err ~= true then
		pcall(handle_or_err.close, handle_or_err)
		Logger.error(LOG, "Cannot configure unbuffered today.log append (%s).",
			tostring(config_detail or configured_or_err))
		return false
	end

	-- The previous process may have stopped midway through a native write. Its
	-- in-memory failure flag cannot establish a record boundary after restart.
	-- Inspect the exact append stream once, before publishing it to the hot path.
	local boundary_stage = "size query"
	local boundary_ok, needs_boundary, append_end = pcall(function()
		local size = handle_or_err:seek("end")
		if type(size) ~= "number" or size < 0 then return nil end
		if size == 0 then return false, size end
		boundary_stage = "tail seek"
		if handle_or_err:seek("set", size - 1) ~= size - 1 then return nil end
		boundary_stage = "tail read"
		local tail = handle_or_err:read(1)
		if type(tail) ~= "string" or #tail ~= 1 then return nil end
		boundary_stage = "append seek"
		if handle_or_err:seek("end") ~= size then return nil end
		return tail ~= "\n", size
	end)
	if not boundary_ok or type(needs_boundary) ~= "boolean" then
		pcall(handle_or_err.close, handle_or_err)
		Logger.error(LOG, "Cannot inspect today.log record boundary at %s; append refused.", boundary_stage)
		return false
	end
	_append_boundary_required = needs_boundary
	_append_end = append_end
	_log_handle = handle_or_err
	return true
end

--- Verify a refused write against the exact retained FILE, then finish its suffix.
--- Each retry bounds reads; already verified bytes remain immutable under the
--- sole writer/rollover custody. Any subsequent refused write restarts the proof.
--- @return boolean accepted True only when the complete owned row is acknowledged.
local function _resume_append()
	local pending = _pending_append
	local handle = pending.handle
	local function refused(stage)
		pending.verified, pending.observed_end = 0, nil
		return _refuse_append(stage)
	end
	if pending.failed then
		local end_ok, observed_end = pcall(handle.seek, handle, "end")
		if not end_ok or type(observed_end) ~= "number"
			or observed_end < pending.anchor or observed_end > pending.anchor + #pending.bytes
			or (pending.observed_end ~= nil and observed_end ~= pending.observed_end) then
			return refused("recovery end validation")
		end
		pending.observed_end = observed_end
		local count = observed_end - pending.anchor
		local seek_ok, position = pcall(handle.seek, handle, "set", pending.anchor + pending.verified)
		if not seek_ok or position ~= pending.anchor + pending.verified then
			return refused("recovery prefix seek")
		end
		local remaining = count - pending.verified
		local amount = math.min(remaining, _recovery_turn_bytes - 1)
		-- read(0) at a verified empty prefix returns clean EOF and clears the
		-- stdio write-error indicator, just as a positive read does.
		local read_ok, bytes, detail, code = pcall(handle.read, handle, amount)
		if not read_ok or detail ~= nil or code ~= nil
			or (amount == 0 and bytes ~= nil and bytes ~= "")
			or (amount > 0 and (type(bytes) ~= "string" or #bytes ~= amount)) then
			return refused("recovery prefix read")
		end
		if amount > 0 and bytes ~= pending.bytes:sub(pending.verified + 1, pending.verified + amount) then
			return refused("recovery prefix comparison")
		end
		pending.verified = pending.verified + amount
		if pending.verified < count then return false end
		local eof_ok, extra, eof_detail, eof_code = pcall(handle.read, handle, 1)
		if not eof_ok or extra ~= nil or eof_detail ~= nil or eof_code ~= nil then
			return refused("recovery EOF validation")
		end
		local restore_ok, restored_end = pcall(handle.seek, handle, "end")
		if not restore_ok or restored_end ~= observed_end then
			return refused("recovery append seek")
		end
	end
	if pending.verified < #pending.bytes then
		local suffix = pending.verified == 0 and pending.bytes or pending.bytes:sub(pending.verified + 1)
		local written, result = pcall(handle.write, handle, suffix)
		if not written or result == nil or result == false then
			pending.failed = true
			return refused("write")
		end
	end
	_append_end = pending.anchor + #pending.bytes
	_append_boundary_required = false
	_pending_append = nil
	-- Rows given back leave their set-aside file only once the journal has them
	if pending.give_back then pending.give_back() end
	return true
end

--- Finishes a refused give-back. No caller holds those rows, so nothing else
--- would ever retry it, and the journal would refuse every later append.
--- @return boolean clear True when no give-back remains pending.
local function _resume_give_back()
	if not (_pending_append and _pending_append.give_back) then return true end
	_append_active = true
	local attempted, accepted = pcall(_resume_append)
	_append_active = false
	return attempted and accepted == true
end

--- Distinguishes the IV input of every sealed field. Journal rows carry no
--- event id yet (ids are allocated at SQL time), so the timestamp, the
--- monotonic clock and a process counter make each one unique instead.
local _seal_sequence = 0
local function _seal_ports(entry)
	_seal_sequence = _seal_sequence + 1
	local token = string.format("journal:%s:%.0f:%d", tostring(entry.timestamp),
		hs.timer.absoluteTime(), _seal_sequence)
	return {
		cipher = TextCipher,
		encode = json.encode,
		iv_id = function(field) return token .. ":" .. field end,
	}
end

local _UNSEAL_PORTS = {
	cipher = TextCipher,
	decode = json.decode,
}

--- The exact entries of the started append receipt, in order, or nil.
--- A refused batch must be retried with exactly these entries.
--- @return table|nil entries A copy of the pending batch.
function M.pending_entries()
	if _pending_append == nil or _pending_append.give_back then return nil end
	local copy = {}
	for index, entry in ipairs(_pending_append.entries) do copy[index] = entry end
	return copy
end

--- Whether a requested batch is exactly the started receipt.
--- @param entries table Requested entries.
--- @return boolean
local function _same_batch(entries)
	local owned = _pending_append.entries
	if #entries ~= #owned then return false end
	for index, entry in ipairs(entries) do
		if owned[index] ~= entry then return false end
	end
	return true
end

--- Serializes one entry into its journal line.
--- @param entry table Event entry.
--- @return string|nil line Complete line without framing, or nil after a logged refusal.
local function _encode_line(entry)
	entry.timestamp = entry.timestamp or _now_ts()
	-- The journal must not keep the readable copy of what the SQL columns seal
	local journaled = JournalSeal.seal(entry, _seal_ports(entry))
	if journaled == nil then return nil end
	local encoded, str = pcall(json.encode, journaled)
	if not encoded or type(str) ~= "string" then
		Logger.error(LOG, "JSON encode failed for journal entry type '%s'.", tostring(entry.type))
		return nil
	end
	return (str:gsub("\n", "")) .. "\n"
end

--- Append several events in order as ONE write, retaining the exact serialized
--- receipt of the whole batch after any refusal. With the configuration folder
--- on a network share every write is a round trip on the thread that serves
--- the event taps, so a drain of N keystroke rows pays one, not N.
--- @param entries table Ordered event entries retained by the deferred FIFO.
--- @param give_back function|nil Run once the rows are written, now or on a later
---        retry this module owns: the caller keeps no receipt of its own.
--- @return boolean True only after every row of the batch is acknowledged.
function M.append_batch(entries, give_back)
	if not _require_init("append_batch") or _pending_rollover or _append_active or _missing_path then return false end
	if type(entries) ~= "table" or #entries == 0 then
		Logger.warn(LOG, "append_batch: empty batch — skipping")
		return false
	end
	for _, entry in ipairs(entries) do
		if type(entry) ~= "table" or type(entry.type) ~= "string" then
			Logger.warn(LOG, "append_batch: invalid entry — skipping")
			return false
		end
	end
	if not _resume_give_back() then return false end
	if _pending_append and not _same_batch(entries) then
		Logger.error(LOG, "Cannot append another batch while the original journal append remains pending.")
		return false
	end
	_append_active = true
	local attempted, accepted = pcall(function()
		if not _pending_append then
			local lines = {}
			for index, entry in ipairs(entries) do
				local line = _encode_line(entry)
				if line == nil then return false end
				lines[index] = line
			end
			if not _log_handle and not _open_append_handle() then return false end
			local owned = {}
			for index, entry in ipairs(entries) do owned[index] = entry end
			_pending_append = { handle = _log_handle, entries = owned, anchor = _append_end,
				bytes = (_append_boundary_required and "\n" or "") .. table.concat(lines),
				verified = 0, failed = false, give_back = give_back }
		end
		return _resume_append()
	end)
	_append_active = false
	if not attempted then
		Logger.error(LOG, "Journal append attempt failed; original ownership preserved.")
		return false
	end
	return accepted
end

--- Append one event, retaining its exact serialized receipt after any refusal.
--- @param entry table The exact event retained by the deferred FIFO operation.
--- @return boolean True only after the complete row is acknowledged.
function M.append_log(entry)
	if type(entry) ~= "table" or type(entry.type) ~= "string" then
		Logger.warn(LOG, "append_log: invalid entry — skipping")
		return false
	end
	return M.append_batch({ entry })
end





-- ==============================================
-- ==============================================
-- ======= 5/ Tail Read (for ingest tick) =======
-- ==============================================
-- ==============================================

--- Opens one raw sealed line, or answers nil.
local function _open_line(line)
	local ok, entry = pcall(json.decode, line)
	return ok and type(entry) == "table" and JournalSeal.unseal(entry, _UNSEAL_PORTS) or nil
end

--- Read newly appended bytes of today.log past the stored watermark. The third
--- result distinguishes a capped batch, committed EOF, and any I/O failure;
--- callers must never infer EOF from an empty list. Stops after
--- INGEST_BATCH_LINES entries to keep each tick short.
--- @return table entries List of parsed {entry, raw} items.
--- @return integer offset New byte offset, or the previous committed offset on failure.
--- @return string status One of READ_STATUS_BATCH, READ_STATUS_EOF, READ_STATUS_FAILED.
function M.read_new_entries()
	if not _require_init("read_new_entries") or _pending_rollover or _append_active or _missing_path
		or not _resume_give_back() or _pending_append then
		return {}, _today_log_offset, M.READ_STATUS_FAILED
	end

	-- An open vault can read the rows set aside: they go back to the journal's end
	if TextCipher.is_enabled() then _set_aside.take_back(_open_line, M.append_batch) end

	-- The offset is only reset by M.rollover(); resetting it here would cause
	-- double-aggregation when day_rollover() calls ingest_once() at midnight
	-- (the date has already changed but the old today.log still needs draining).
	local today = _today()
	if not _today_log_date then _today_log_date = today end

	local open_ok, fh, open_detail, open_code = pcall(io.open, _paths.today_log_path, "r")
	if not open_ok or not fh then
		if open_ok and open_code == ENOENT_ERROR_CODE and _today_log_offset == 0 and not _log_handle then
			return {}, _today_log_offset, M.READ_STATUS_EOF
		end
		if open_ok and open_code == ENOENT_ERROR_CODE then _missing_path = true end
		Logger.warn(LOG, "Cannot open today.log; committed offset %d preserved "
			.. "(failure content withheld; terminal type: %s).",
			_today_log_offset, type(open_detail))
		return {}, _today_log_offset, M.READ_STATUS_FAILED
	end

	local function fail_read(stage)
		pcall(fh.close, fh)
		Logger.warn(LOG, "today.log tail read failed at %s; committed offset %d preserved.",
			stage, _today_log_offset)
		return {}, _today_log_offset, M.READ_STATUS_FAILED
	end

	local size_ok, size = pcall(fh.seek, fh, "end")
	if not size_ok or type(size) ~= "number" then return fail_read("size query") end
	if size < _today_log_offset then return fail_read("offset validation") end
	if size == _today_log_offset then
		local close_ok, closed = pcall(fh.close, fh)
		if not close_ok or closed ~= true then
			Logger.warn(LOG, "today.log EOF close failed; committed offset %d preserved.",
				_today_log_offset)
			return {}, _today_log_offset, M.READ_STATUS_FAILED
		end
		return {}, _today_log_offset, M.READ_STATUS_EOF
	end

	local seek_ok, start_offset = pcall(fh.seek, fh, "set", _today_log_offset)
	if not seek_ok or start_offset ~= _today_log_offset then return fail_read("initial seek") end

	local out, lines, sealed = {}, 0, {}
	local reached_eof = false
	while lines < INGEST_BATCH_LINES do
		local read_ok, line, read_detail, read_code = pcall(fh.read, fh, "*l")
		if not read_ok then return fail_read("line read") end
		if line == nil then
			if read_detail ~= nil or read_code ~= nil then return fail_read("line read") end
			reached_eof = true
			break
		end
		if type(line) ~= "string" then return fail_read("line type validation") end
		local ok, entry = pcall(json.decode, line)
		if ok and type(entry) == "table" then
			-- An unopenable sealed row is complete but unreadable: skipping it as
			-- malformed would acknowledge typed text that never reached SQLite.
			if JournalSeal.unseal(entry, _UNSEAL_PORTS) == nil then
				sealed[#sealed + 1] = line
				entry = nil
			end
		end
		if ok and type(entry) == "table" and type(entry.type) == "string"
		   and type(entry.timestamp) == "string" then
			table.insert(out, { entry = entry, raw = line })
		end
		if entry ~= nil then lines = lines + 1 end
	end

	local offset_ok, new_offset = pcall(fh.seek, fh, "cur")
	if not offset_ok or type(new_offset) ~= "number" then return fail_read("final seek") end
	if new_offset > size then return fail_read("snapshot validation") end
	if reached_eof and new_offset ~= size then return fail_read("EOF validation") end

	local close_ok, closed = pcall(fh.close, fh)
	if not close_ok or closed ~= true then
		Logger.warn(LOG, "today.log tail-read close failed; committed offset %d preserved.",
			_today_log_offset)
		return {}, _today_log_offset, M.READ_STATUS_FAILED
	end
	if #sealed > 0 and not _set_aside.keep(sealed) then
		return {}, _today_log_offset, M.READ_STATUS_FAILED
	end
	-- Bytes without a usable row (rows set aside, a line torn by a crash) are
	-- consumed here: no ingest follows, and the rotation retires only a journal
	-- read to its end
	if #out == 0 then _today_log_offset = new_offset end
	return out, new_offset, reached_eof and M.READ_STATUS_EOF or M.READ_STATUS_BATCH
end





-- =======================================
-- =======================================
-- ======= 6/ Day Rollover Handler =======
-- =======================================
-- =======================================

--- Closes only the stream already owned by this rotation generation.
local function _close_rollover_stream()
	if not _log_handle then return true end
	local closed, ack = pcall(_log_handle.close, _log_handle)
	if (closed and ack == true) or io.type(_log_handle) == "closed file" then
		_log_handle = nil
		_append_end = nil
		return true
	end
	Logger.error(LOG, "Rollover journal stream close remains pending; writer fenced.")
	return false
end

--- Retires a drained journal through the canonical ledger's durable owner.
--- A failed attempt keeps its exact dates and stream fenced for resume before
--- any queue drain or tail read. Reset acknowledgement distinguishes cleanup-only
--- retries after terminal publication from attempts that still need preparation.
--- @param data_sql_path string Canonical local ledger path.
--- @param read_status string Committed EOF required when beginning an attempt.
--- @param reset function Idempotent transactional cache reset.
--- @param origin function Existing complete-ledger admission predicate.
--- @return boolean committed True only after durable intent and native cleanup settle.
function M.rollover(data_sql_path, read_status, reset, origin)
	if not _require_init("rollover") or _pending_append or _append_active then return false end
	if not _pending_rollover then
		if read_status ~= M.READ_STATUS_EOF then
			Logger.warn(LOG, "rollover refused without a committed EOF status; today.log preserved.")
			return false
		end
		_pending_rollover = { offset = _today_log_offset,
			previous_date = _today_log_date or "", date = _today(), reset_committed = false }
	end
	if not _close_rollover_stream() then return false end
	local pending = _pending_rollover
	local function checked_reset(next_date, completion)
		if next_date ~= pending.date or reset(next_date, completion) ~= true then return false end
		pending.reset_committed, pending.completion = true, completion
		return true
	end
	local committed
	if pending.reset_committed then
		-- Terminal publication may already have succeeded before release refused.
		-- Recovery never prepares a new retirement when only cleanup remains.
		committed = LedgerAppend.recover(data_sql_path, "", _paths.today_log_path, checked_reset, pending.completion)
	else
		committed = LedgerAppend.rollover(data_sql_path, _paths.today_log_path, pending.offset,
			pending.previous_date, pending.date, checked_reset, origin)
	end
	if committed ~= true then return false end
	_today_log_offset, _today_log_date = 0, pending.date
	_append_boundary_required = false
	_missing_path = false
	_pending_rollover = nil
	return true
end





-- ==============================
-- ==============================
-- ======= 7/ Initializer =======
-- ==============================
-- ==============================

--- Initialize the rotation module with resolved paths and shared state.
--- @param deps table Must contain: paths (table), state (table), recovery_turn_bytes
---                   (integer > 1, the [limits] journal_recovery_turn_bytes budget).
---                   May also carry: today_log_offset (integer), today_log_date (string).
function M.init(deps)
	Logger.start(LOG, "Initializing…")
	if type(deps) ~= "table"
		or type(deps.paths) ~= "table"
		or type(deps.state) ~= "table"
		or math.type(deps.recovery_turn_bytes) ~= "integer"
		or deps.recovery_turn_bytes < 2 then
		Logger.error(LOG, "M.init(): invalid deps — rotation module non-functional.")
		return
	end
	if _initialized then
		Logger.warn(LOG, "M.init() called more than once — ignoring duplicate call.")
		return
	end
	_paths = deps.paths
	_set_aside = SetAside.new(_paths.today_log_path)
	_state = deps.state
	_recovery_turn_bytes = deps.recovery_turn_bytes
	_today_log_offset = deps.today_log_offset or 0
	_today_log_date   = deps.today_log_date   or nil
	_append_boundary_required = false

	-- Open a persistent append handle for today.log so the hot path never
	-- pays the cost of open()/close() on every keystroke.
	if not _open_append_handle() then
		Logger.error(LOG, "Cannot open today.log at %s for append — log writes will fail.",
			_paths.today_log_path)
	end

	_initialized = true
	Logger.success(LOG, "Initialized (offset=%d).", _today_log_offset)
end

return M
