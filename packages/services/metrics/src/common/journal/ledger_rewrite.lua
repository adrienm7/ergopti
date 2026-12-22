--- _shared/metrics/engine/journal/ledger_rewrite.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite (Shared)
--- DESCRIPTION:
--- Seals the typed text that an append-only data.sql already holds. The file is
--- copied statement by statement into a stage beside it, with every clear or
--- version 1 value of this device sealed by the metrics vault, then the stage
--- replaces the file in one move.
---
--- WHY IT EXISTS:
--- On macOS data.sql is the store and SQLite its cache: converting the cached
--- rows alone would protect nothing, because the clear rows stay in the synced
--- folder and come back with the next cache. Windows rewrites its own ledger the
--- same way (windows/metrics/engine/privacy/text_migration.ahk) and Linux
--- regenerates the file from its database (linux/metrics/engine/ledger.lua).
---
--- FEATURES & RATIONALE:
--- 1. The original is untouched until the move. A stop at any point leaves it
---    whole, and the state a step returns resumes the copy where it stopped.
--- 2. Appends go on meanwhile. The copy only ever reads complete statements of
---    a growing file, and the owner publishes in the same turn that found
---    nothing left to read, so no appended row can fall between the two.
--- 3. Everything that is not a typing row of this device passes byte for byte:
---    the batch and rollover markers position the journal reader, and another
---    device's rows belong to its key.
--- 4. Fail closed: a typing row this parser does not understand stops the pass
---    instead of being copied in clear under a claim that all is sealed.
--- 5. Pure: files, cipher and clock are ports, so a test drives every stop.
--- ==============================================================================

local M = {}

local Plan = require("metrics.engine.privacy.text_migration_core")
local SqliteLiteral = require("core.fs.engine.sqlite.literal")

--- Bytes read per block.
M.READ_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")

local INSERT_PREFIX = "^INSERT OR IGNORE INTO ([%w_]+)%s*%("





-- ==============================
-- ==============================
-- ======= 1/ SQL parsing =======
-- ==============================
-- ==============================

--- Position after the string literal that opens at `at`, or nil when it is cut.
local function literal_end(sql, at)
	local from = at + 1
	while true do
		local quote = sql:find("'", from, true)
		if not quote then return nil end
		if sql:byte(quote + 1) ~= 39 then return quote + 1 end
		from = quote + 2
	end
end

--- Position of the `;` ending the statement that starts at `at`, or nil when the
--- text does not hold it yet. Typed text can carry semicolons, quotes and dashes.
--- @param sql string
--- @param at integer
--- @return integer|nil
function M.statement_end(sql, at)
	local from = at
	while true do
		local found = sql:find("['%-;]", from)
		if not found then return nil end
		local byte = sql:byte(found)
		if byte == 59 then return found end
		if byte == 39 then
			from = literal_end(sql, found)
		elseif sql:byte(found + 1) == 45 then
			local line = sql:find("\n", found, true)
			from = line and line + 1 or nil
		else
			from = found + 1
		end
		if not from then return nil end
	end
end

--- Position of the first byte that is neither blank nor in a `--` comment.
local function code_start(sql)
	local at = 1
	while true do
		at = sql:find("%S", at)
		if not at then return #sql + 1 end
		if sql:sub(at, at + 1) ~= "--" then return at end
		local line = sql:find("\n", at, true)
		if not line then return #sql + 1 end
		at = line + 1
	end
end

--- Splits a parenthesised list into its fields and returns the closing position.
--- @param sql string
--- @param open integer Position of the opening parenthesis.
--- @return table|nil fields { { from, to } }, integer|nil close
local function split_list(sql, open)
	local fields, start, depth, from = {}, open + 1, 1, open + 1
	while true do
		local found = sql:find("['(),]", from)
		if not found then return nil end
		local byte = sql:byte(found)
		if byte == 39 then
			from = literal_end(sql, found)
			if not from then return nil end
		else
			if byte == 40 then
				depth = depth + 1
			elseif byte == 41 then
				depth = depth - 1
				if depth == 0 then
					fields[#fields + 1] = { start, found - 1 }
					return fields, found
				end
			elseif depth == 1 then
				fields[#fields + 1] = { start, found - 1 }
				start = found + 1
			end
			from = found + 1
		end
	end
end

local function trimmed(sql, field)
	return (sql:sub(field[1], field[2]):match("^%s*(.-)%s*$"))
end





-- =======================================
-- =======================================
-- ======= 2/ Statement conversion =======
-- =======================================
-- =======================================

--- Seals the typed text of one statement.
--- @param sql string One complete statement, with the blanks and comments before it.
--- @param device_id string The local device.
--- @param cipher table The driver's text cipher, its vault unlocked.
--- @return string|nil sql The statement to store, nil when it cannot be converted.
--- @return integer|string changed Values sealed, or the reason of the refusal.
--- @return integer|nil kept Version 1 values this machine's key cannot open.
function M.convert(sql, device_id, cipher)
	local start = code_start(sql)
	local head = sql:sub(start, start + 80)
	local name = head:match(INSERT_PREFIX)
	local spec = name and Plan.SEALED_TABLES[name]
	if not spec then
		-- Any other way of writing to a sealed table is one this parser would miss
		if not head:find("^DELETE%s") then
			for word in head:match("^[^'(]*"):gmatch("[%w_]+") do
				if Plan.SEALED_TABLES[word] then return nil, "unsupported statement on " .. word end
			end
		end
		return sql, 0, 0
	end
	local names, names_close = split_list(sql, sql:find("(", start, true))
	local values_open = names_close and sql:match("^%s*VALUES%s*()%(", names_close + 1)
	local values = values_open and split_list(sql, values_open)
	if not values or #values ~= #names then return nil, "unreadable row" end
	local index = {}
	for position, field in ipairs(names) do index[trimmed(sql, field)] = position end
	if not index.device_id or not index.id then return nil, "row without an identity" end
	if SqliteLiteral.decode(trimmed(sql, values[index.device_id])) ~= device_id then return sql, 0, 0 end
	local row_id = trimmed(sql, values[index.id])
	local replaced, changed, kept = {}, 0, 0
	for _, column in ipairs(spec.columns) do
		local position = index[column.name]
		local literal = position and trimmed(sql, values[position]) or "NULL"
		if literal ~= "NULL" then
			local value = SqliteLiteral.decode(literal)
			if value == nil then return nil, "unreadable " .. column.name end
			if Plan.needs_seal(value) then
				local sealed, keep = Plan.seal(cipher, device_id, row_id .. column.iv_suffix, value)
				if sealed then
					replaced[position], changed = "'" .. SqliteLiteral.escape(sealed) .. "'", changed + 1
				elseif keep then
					kept = kept + 1
				else
					return nil, "a value could not be sealed"
				end
			end
		end
	end
	for _, column in ipairs(spec.cleared) do
		local position = index[column]
		if position and trimmed(sql, values[position]) ~= "NULL" then
			replaced[position], changed = "NULL", changed + 1
		end
	end
	if changed == 0 then return sql, 0, kept end
	local out, from = {}, 1
	for position, field in ipairs(values) do
		if replaced[position] then
			out[#out + 1] = sql:sub(from, field[1] - 1)
			if position > 1 then out[#out + 1] = " " end
			out[#out + 1] = replaced[position]
			from = field[2] + 1
		end
	end
	out[#out + 1] = sql:sub(from)
	return table.concat(out), changed, kept
end





-- ====================================
-- ====================================
-- ======= 3/ Resumable rewrite =======
-- ====================================
-- ====================================

--- Whether a persisted state can be resumed.
local function is_state(state)
	if type(state) ~= "table" then return false end
	for _, key in ipairs({ "source", "stage", "changed", "kept" }) do
		if type(state[key]) ~= "number" or state[key] < 0 or state[key] % 1 ~= 0 then return false end
	end
	return true
end

--- Starts or resumes the rewrite of one ledger.
--- @param options table {
---   device_id = string, cipher = the driver's text cipher,
---   state = table|nil: what state() returned before a stop, for this same ledger,
---   files = {
---     read = function(offset, count) -> string|nil: the ledger's bytes, "" at its end,
---     write = function(offset, text) -> boolean: puts bytes in the stage and reads them back,
---     publish = function(source_size, stage_size) -> "done", "wait" or nil, reason:
---       replaces the ledger by a stage of exactly that size; "wait" asks for
---       another step, because the ledger grew or is being appended to,
---     discard = function(): removes the stage },
---   now_ms = function, budget_ms = number }
--- @return table rewrite { step, state, cancel }
function M.new(options)
	local files, device_id, cipher = options.files, options.device_id, options.cipher
	assert(type(device_id) == "string" and device_id ~= "", "a ledger rewrite needs its device")
	for _, name in ipairs({ "read", "write", "publish", "discard" }) do
		assert(type(files[name]) == "function", "a ledger rewrite needs the port " .. name)
	end
	-- Offsets of the ledger bytes copied and of the stage bytes written
	local state = is_state(options.state) and options.state or { source = 0, stage = 0, changed = 0, kept = 0 }
	local rewrite = {}

	--- Copies the statements of `text` that are complete, up to the deadline.
	--- @return integer|nil consumed, string|nil reason
	local function copy(text, deadline)
		local out, consumed, size = {}, 0, 0
		repeat
			local finish = M.statement_end(text, consumed + 1)
			if not finish then break end
			local converted, changed, kept = M.convert(text:sub(consumed + 1, finish), device_id, cipher)
			if not converted then return nil, changed end
			out[#out + 1], size, consumed = converted, size + #converted, finish
			state.changed, state.kept = state.changed + changed, state.kept + kept
		until options.now_ms() >= deadline
		if size > 0 then
			if files.write(state.stage, table.concat(out)) ~= true then return nil, "the stage could not be written" end
			state.source, state.stage = state.source + consumed, state.stage + size
		end
		return consumed
	end

	--- Runs one bounded step.
	--- @return string status "more", "done" or "failed"
	--- @return string|nil reason
	function rewrite.step()
		local deadline = options.now_ms() + options.budget_ms
		local text, at_end = "", false
		while true do
			local block = files.read(state.source + #text, M.READ_BYTES)
			if type(block) ~= "string" then return "failed", "the ledger could not be read" end
			at_end = block == ""
			text = text .. block
			local consumed, reason = copy(text, deadline)
			if not consumed then return "failed", reason end
			text = text:sub(consumed + 1)
			if at_end then
				if options.now_ms() >= deadline and M.statement_end(text, 1) then return "more" end
				break
			end
			-- A statement larger than one block keeps reading: a step must progress
			if consumed > 0 and options.now_ms() >= deadline then return "more" end
		end
		if code_start(text) <= #text then return "failed", "the ledger ends inside a statement" end
		-- Nothing to seal: the ledger stays the file it is
		if state.changed == 0 then
			files.discard()
			return "done"
		end
		-- Trailing comments and blanks: the rollover marker is one
		local size = state.stage
		if text ~= "" then
			if files.write(size, text) ~= true then return "failed", "the stage could not be written" end
		end
		local published, reason = files.publish(state.source + #text, size + #text)
		if published == "done" or published == "wait" then return published == "done" and "done" or "more" end
		return "failed", reason
	end

	--- The resume point: { source, stage, changed, kept }, plain data.
	function rewrite.state()
		return { source = state.source, stage = state.stage, changed = state.changed, kept = state.kept }
	end

	--- Abandons the copy; the ledger was never touched.
	function rewrite.cancel() files.discard() end

	return rewrite
end

return M
