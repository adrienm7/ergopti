--- _shared/metrics/engine/privacy/text_migration_runner.lua

--- ==============================================================================
--- MODULE: Typed-Text Migration Runner (shared)
--- DESCRIPTION:
--- The state machine that walks events_typing in batches and converts each row
--- between clear text and the at-rest envelope. Linux and macOS both instantiate
--- it; only the database access and the scheduling differ between them, and both
--- are injected.
---
--- WHY IT IS SHARED:
--- The hard parts of this pass — where the cursor may advance, what counts as a
--- successful conversion, when to stop rather than write — are identical on both
--- drivers and are exactly the parts that are easy to get subtly wrong. Two
--- copies would be two places for the fail-closed rule to rot, and the one that
--- rotted would lose a user's data silently.
---
--- FEATURES & RATIONALE:
--- 1. The cursor advances only AFTER the batch it covers has been written. A
---    cursor that ran ahead of the write would skip those rows forever, which is
---    the one failure mode that looks like success.
--- 2. Fail CLOSED in both directions, checked against what SUCCESS looks like
---    rather than against an error code: encrypt() hands back the plaintext when
---    the toggle is off, and decrypt() hands back the empty string when the key
---    is missing, so "it returned something" proves nothing.
---    A vault pass goes further: the new envelope is opened again and must give
---    back the exact text before the old form is replaced. A version 1 value
---    this machine's key cannot open is kept as it is and counted: rewriting it
---    would lose it, and stopping there would leave every later row in clear.
--- 3. Idempotent, therefore restart-safe. needs_conversion() skips a value
---    already in the target state, so a re-run after an interruption converges
---    whether or not the stored cursor survived.
--- 4. One table after another. A vault seals four of them
---    (text_migration_core.VAULT_TABLES); the resume point names the one it
---    stands in, and their ids are never compared with each other.
--- 5. Injected backend. The runner never opens a database and never spawns
---    anything, so a test can drive the whole algorithm over an in-memory table
---    and assert that a round trip returns the original bytes.
--- ==============================================================================

local M = {}

local Plan       = require("metrics.engine.privacy.text_migration_core")
local TextCrypto = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

--- meta key holding "<mode>:<cursor>", or "<mode>:<table>:<cursor>" past the
--- first table, so a restart resumes instead of re-reading every row. Stored in the database rather than beside it: a sidecar file could
--- describe a database that has since been replaced.
M.CURSOR_META_KEY = "text_migration_cursor"

--- Separator inside that value. Neither field can contain it.
local CURSOR_SEPARATOR = ":"

--- Rows converted between two progress lines. Low enough to show that a long
--- migration is alive, high enough not to flood the log.
local PROGRESS_LOG_INTERVAL_ROWS = 500





-- ===========================
-- ===========================
-- ======= 2/ Instance =======
-- ===========================
-- ===========================

--- Creates a runner.
--- @param deps table Must contain:
---   logger  table    The driver's logger (error/warn/info/start/success).
---   log_tag string   Tag passed as the logger's first argument.
---   cipher  table    The driver's text_cipher (encrypt/decrypt, and
---                    legacy_available for a vault pass).
---   backend table    available()/count(device, table)/fetch(device, after_id, limit, table)/
---                    apply(device, updates, table)/get_cursor/set_cursor/clear_rich_text.
---   slice   table|nil { now_ms = function, budget_ms = number }: a batch stops at
---                    the first row that ends after the budget, so a slice never
---                    holds the thread that serves the keyboard. Whole batches
---                    without it.
--- @return table|nil The runner, or nil when a dependency is missing.
function M.new(deps)
	if type(deps) ~= "table"
		or type(deps.logger)  ~= "table"
		or type(deps.log_tag) ~= "string"
		or type(deps.cipher)  ~= "table"
		or type(deps.backend) ~= "table" then
		return nil
	end

	local Logger  = deps.logger
	local LOG     = deps.log_tag
	local Cipher  = deps.cipher
	local backend = deps.backend
	local slice   = deps.slice
	if slice ~= nil then
		assert(type(slice) == "table" and type(slice.now_ms) == "function" and type(slice.budget_ms) == "number",
			"a migration slice needs now_ms and budget_ms")
	end

	-- Declared before every closure that reads them: in Lua the scope of a local
	-- starts AFTER its declaration, so a closure written above one of these would
	-- capture a nil GLOBAL of the same name and silently never see the state.
	local mode = nil
	local device_id = nil
	local cursor = 0
	-- The tables of this pass, and the one the cursor stands in.
	local tables = {}
	local position = 1
	local scanned = 0
	local converted = 0
	-- Values a vault pass left in version 1 because their key is not this machine's.
	local kept = 0
	local total = 0
	local last_logged = 0
	-- The direction of the last pass that reached the end of the table.
	local completed = nil

	local runner = {}

	--- Splits a stored resume point.
	--- @return string|nil mode, number|nil cursor, integer|nil position of its table
	local function parse_cursor(stored)
		if type(stored) ~= "string" then return nil end
		local fields = {}
		for field in (stored .. CURSOR_SEPARATOR):gmatch("([^" .. CURSOR_SEPARATOR .. "]*)" .. CURSOR_SEPARATOR) do
			fields[#fields + 1] = field
		end
		if #fields < 2 or #fields > 3 or not Plan.MODES[fields[1]] then return nil end
		local exact = Plan.exact_id(fields[#fields])
		if exact == nil then return nil end
		if #fields == 2 then return fields[1], exact, 1 end
		for index, name in ipairs(Plan.tables_for(fields[1])) do
			if name == fields[2] then return fields[1], exact, index end
		end
		return nil
	end

	--- Reads the resume point for a direction.
	--- @return number|nil cursor, integer|nil position
	local function read_cursor(for_mode)
		local stored = backend.get_cursor()
		if stored == nil then return 0, 1 end
		local stored_mode, exact, at = parse_cursor(stored)
		if not stored_mode then return nil end
		-- A cursor from the other direction says nothing about this pass.
		if stored_mode ~= for_mode then return 0, 1 end
		return exact, at
	end

	--- Persists the resume point. Advances cover only committed rows; the initial
	--- publication also owns a pass stopped before its first periodic slice.
	--- @return boolean acknowledged Only an explicit committed receipt succeeds.
	local function write_cursor()
		local owner = position > 1 and tables[position] .. CURSOR_SEPARATOR or ""
		return backend.set_cursor(mode .. CURSOR_SEPARATOR .. owner .. string.format("%.0f", cursor)) == true
	end

	--- Stops the pass, leaving every already-converted row converted.
	local function abort(reason)
		Logger.error(LOG, "At-rest migration stopped after %d row(s): %s. "
			.. "Remaining rows are unchanged and still readable.", converted, reason)
		mode = nil
		return false
	end

	--- Goes on with the next table, or marks the pass finished.
	--- @return boolean True when there is more to do.
	local function finish()
		if position < #tables then
			position, cursor = position + 1, 0
			if not write_cursor() then return abort("the resume point of the next table could not be written") end
			return true
		end
		if not write_cursor() then return abort("the final resume point could not be written") end
		Logger.success(LOG, "At-rest migration finished: %d row(s) converted, %d scanned.",
			converted, scanned)
		if kept > 0 then
			Logger.warn(LOG, "%d stored value(s) were sealed on another machine or are damaged; they were kept unchanged.", kept)
		end
		completed = mode
		mode = nil
		return false
	end

	--- Converts ONE column value, or returns nil when it cannot be converted.
	--- @return string|nil result, boolean|nil keep True when the value stays as it is.
	local function convert_value(value, row_id, column)
		local iv_event_id = Plan.iv_event_id(row_id, column, tables[position])
		if not iv_event_id then return nil end
		if mode == Plan.MODE_VAULT then return Plan.seal(Cipher, device_id, iv_event_id, value) end

		if mode == Plan.MODE_ENCRYPT then
			local wrapped = Cipher.encrypt(device_id, iv_event_id, value)
			-- encrypt() returns the plaintext untouched when the toggle is off, so
			-- only the envelope marker proves anything actually happened.
			if type(wrapped) ~= "string" or not TextCrypto.is_encrypted(wrapped) then return nil end
			return wrapped
		end

		local plain = Cipher.decrypt(value)
		-- An envelope never wraps an empty value (encrypt skips those), so an empty
		-- result means the decryption failed. Writing it would erase the row.
		if type(plain) ~= "string" or plain == "" then return nil end
		return plain
	end

	--- Lists the rewrites one row needs.
	--- @return table|nil assignments, boolean failed.
	local function plan_row(row_id, values)
		local assignments = {}
		for _, spec in ipairs(Plan.SEALED_TABLES[tables[position]].columns) do
			local value = values[spec.name]
			if Plan.needs_conversion(mode, value, TextCrypto.is_encrypted, VaultCodec.is_envelope) then
				local result, keep = convert_value(value, row_id, spec.name)
				if keep then
					kept = kept + 1
				elseif result == nil then
					return nil, true
				else
					assignments[#assignments + 1] = { name = spec.name, value = result }
				end
			end
		end
		return assignments, false
	end

	--- Starts a pass.
	--- @param wanted_mode string One of Plan.MODES.
	--- @param owner       string The LOCAL device; foreign rows are never touched.
	--- @return boolean True when a pass is now in flight.
	function runner.start(wanted_mode, owner)
		if not Plan.MODES[wanted_mode] then
			Logger.error(LOG, "start(): unknown migration mode '%s'.", tostring(wanted_mode))
			return false
		end
		if type(owner) ~= "string" or owner == "" then
			Logger.error(LOG, "start(): a device id is required — refusing to touch every device's rows.")
			return false
		end
		if not backend.available() then
			Logger.warn(LOG, "No database open — nothing to migrate.")
			return false
		end

		mode        = wanted_mode
		device_id   = owner
		scanned     = 0
		converted   = 0
		kept        = 0
		last_logged = 0
		completed   = nil
		tables      = Plan.tables_for(wanted_mode)
		cursor, position = read_cursor(wanted_mode)
		if cursor == nil then return abort("the stored resume point is not an exact supported integer") end
		total       = 0
		for index = position, #tables do total = total + backend.count(owner, tables[index]) end

		-- The formatted copy has no decrypting reader, so an encrypting pass empties
		-- it before anything else rather than leave typed text in clear.
		if wanted_mode ~= Plan.MODE_DECRYPT and backend.clear_rich_text(owner) ~= true then
			return abort("the formatted copy of the typed text could not be cleared")
		end

		-- Boot resumes only durable intent. The daemon may stop before its first
		-- periodic slice, so accepting a RAM-only pass would strand old rows.
		if not write_cursor() then return abort("the initial resume point could not be written") end
		Logger.start(LOG, "At-rest migration (%s) over %d row(s), resuming after id %d…",
			wanted_mode, total, cursor)
		return true
	end

	--- Resumes a pass a previous run left unfinished, and ONLY that.
	--- Used at start-up, where an unconditional start() would re-read every row of
	--- a year-long history on machines that never enabled the setting at all.
	--- @return boolean True when a pass is now in flight.
	function runner.resume(wanted_mode, owner)
		if not backend.available() then return false end
		local stored = backend.get_cursor()
		if type(stored) ~= "string" or type(wanted_mode) ~= "string" then return false end
		local prefix = wanted_mode .. CURSOR_SEPARATOR
		if stored:sub(1, #prefix) ~= prefix then return false end
		if parse_cursor(stored) == nil then
			Logger.error(LOG, "At-rest migration could not resume: the stored resume point is not an exact supported integer.")
			return false
		end
		return runner.start(wanted_mode, owner)
	end

	--- Plans the writes of a batch, up to the time budget.
	--- @param rows table What backend.fetch() answered.
	--- @return table|nil batch { updates, cursor, cut }: cut when the budget ended it.
	--- @return string|nil reason
	local function plan_batch(rows)
		local batch = { updates = {}, cursor = cursor, cut = false }
		local deadline = slice and slice.now_ms() + slice.budget_ms or math.huge
		for _, row in ipairs(rows) do
			local id = type(row) == "table" and Plan.exact_id(row.id) or nil
			if id == nil or id <= batch.cursor then return nil, "the batch contains an unsupported or unordered row id" end
			batch.cursor = id
			scanned = scanned + 1
			local assignments, failed = plan_row(id, row.values)
			if failed then return nil, string.format("row %d could not be converted", id) end
			if #assignments > 0 then batch.updates[#batch.updates + 1] = { id = id, assignments = assignments } end
			if slice and slice.now_ms() >= deadline then
				batch.cut = true
				break
			end
		end
		return batch
	end

	local function log_progress()
		if converted - last_logged < PROGRESS_LOG_INTERVAL_ROWS then return end
		last_logged = converted
		Logger.info(LOG, "At-rest migration: %d/%d row(s) scanned, %d converted.", scanned, total, converted)
	end

	--- Converts one bounded batch. A no-op when no pass is in flight.
	--- @return boolean True when there is more to do.
	function runner.pump()
		if not mode then return false end

		local rows = backend.fetch(device_id, cursor, Plan.DEFAULT_BATCH_SIZE, tables[position])
		if rows == nil then return abort("the batch could not be read") end
		if #rows == 0 then return finish() end
		local batch, reason = plan_batch(rows)
		if not batch then return abort(reason) end
		if not backend.apply(device_id, batch.updates, tables[position]) then
			return abort("the batch could not be written")
		end
		converted = converted + #batch.updates

		-- Only now: the cursor must never claim ground the write did not cover.
		cursor = batch.cursor
		if not write_cursor() then return abort("the batch resume point could not be written") end
		log_progress()

		-- A short batch means the cursor has passed the last row.
		if not batch.cut and #rows < Plan.DEFAULT_BATCH_SIZE then return finish() end
		return true
	end

	--- Stops the pass. Already-converted rows stay converted and the stored cursor
	--- lets a later call resume from there, so this is a pause and not a revert.
	function runner.cancel()
		if not mode then return end
		Logger.info(LOG, "At-rest migration cancelled after %d converted row(s).", converted)
		mode = nil
	end

	--- Whether a pass is in flight.
	--- @return boolean
	function runner.is_running()
		return mode ~= nil
	end

	--- Snapshot of the pass, for the menu and for diagnostics.
	--- @return table
	function runner.get_progress()
		return {
			running   = mode ~= nil,
			mode      = mode,
			scanned   = scanned,
			converted = converted,
			kept      = kept,
			completed = completed,
			total     = total,
			cursor    = cursor,
		}
	end

	return runner
end

return M
